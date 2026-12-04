/**
 * @description Bulkified handler for Patna NBFC Service Cloud Case business rules:
 *              1. Normalizes Loan Account Numbers.
 *              2. Auto-elevates Priority & SLA Tier for Regulatory/Risk keywords and MSME VIP phone calls.
 *              3. Bulk-assigns active Account Entitlements (or default Patna NBFC Entitlement) so SLA Milestones fire.
 *              4. Calculates Handling Time (Minutes) and First Contact Resolution on Case closure.
 *              5. Creates compliance audit Tasks and completes First Response Milestones in bulk.
 */
public with sharing class CaseTriggerHandler {
    public static final String DEFAULT_ENTITLEMENT_NAME = 'Patna NBFC Standard Entitlement';
    public static final String FIRST_RESPONSE_MILESTONE = 'First Response';
    public static final String TIER_REGULATORY = 'Regulatory Escalation';
    public static final String TIER_PRIORITY_GOLD = 'Priority Gold';
    public static final String TIER_STANDARD = 'Standard';

    private static final List<String> REGULATORY_KEYWORDS = new List<String>{
        'rbi',
        'ombudsman',
        'fraud',
        'unauthorized',
        'legal',
        'foreclosure dispute'
    };

    @TestVisible
    private static Boolean bypassTrigger = false;

    @TestVisible
    private static Set<Id> processedAuditCaseIds = new Set<Id>();

    /**
     * @description Dispatcher invoked by CaseTrigger.
     */
    public static void run(
        System.TriggerOperation operation,
        List<Case> newList,
        Map<Id, Case> oldMap
    ) {
        if (bypassTrigger || newList == null || newList.isEmpty()) {
            return;
        }

        switch on operation {
            when BEFORE_INSERT {
                handleBeforeInsert(newList);
            }
            when BEFORE_UPDATE {
                handleBeforeUpdate(newList, oldMap);
            }
            when AFTER_INSERT {
                handleAfterInsert(newList);
            }
            when AFTER_UPDATE {
                handleAfterUpdate(newList, oldMap);
            }
        }
    }

    private static void handleBeforeInsert(List<Case> newList) {
        normalizeLoanAccountNumbers(newList);
        applyPriorityAndSlaRules(newList, null);
        assignEntitlementsInBulk(newList);
    }

    private static void handleBeforeUpdate(List<Case> newList, Map<Id, Case> oldMap) {
        normalizeLoanAccountNumbers(newList);
        applyPriorityAndSlaRules(newList, oldMap);
        assignEntitlementsInBulk(newList);
        populateClosureMetrics(newList, oldMap);
    }

    private static void handleAfterInsert(List<Case> newList) {
        createRegulatoryAuditTasks(newList, null);
    }

    private static void handleAfterUpdate(List<Case> newList, Map<Id, Case> oldMap) {
        createRegulatoryAuditTasks(newList, oldMap);
        completeFirstResponseMilestones(newList, oldMap);
    }

    /**
     * @description Trims and uppercases Loan_Account_Number__c for consistent reporting and matching.
     */
    private static void normalizeLoanAccountNumbers(List<Case> cases) {
        for (Case c : cases) {
            if (String.isNotBlank(c.Loan_Account_Number__c)) {
                c.Loan_Account_Number__c = c.Loan_Account_Number__c.trim().toUpperCase();
            }
        }
    }

    /**
     * @description Evaluates NBFC regulatory keywords and VIP MSME phone channel rules without SOQL/DML.
     */
    private static void applyPriorityAndSlaRules(List<Case> newList, Map<Id, Case> oldMap) {
        for (Case c : newList) {
            Case oldCase = (oldMap != null) ? oldMap.get(c.Id) : null;

            Boolean contentChanged = (oldCase == null)
                || c.Subject != oldCase.Subject
                || c.Description != oldCase.Description
                || c.Loan_Product_Type__c != oldCase.Loan_Product_Type__c
                || c.Origin != oldCase.Origin;

            if (!contentChanged && c.Auto_Priority_Applied__c == true) {
                continue;
            }

            String combinedText = ((c.Subject != null ? c.Subject : '') + ' ' +
                (c.Description != null ? c.Description : '')).toLowerCase();

            String matchedKeyword = findRegulatoryKeyword(combinedText);
            Boolean isMsmePhoneVip = (c.Loan_Product_Type__c == 'MSME Business Loan' && c.Origin == 'Phone');

            if (matchedKeyword != null) {
                c.Priority = 'High';
                c.SLA_Tier__c = TIER_REGULATORY;
                c.Auto_Priority_Applied__c = true;
                if (String.isBlank(c.Escalation_Reason__c)) {
                    c.Escalation_Reason__c = 'Auto-flagged regulatory keyword: ' + matchedKeyword.toUpperCase();
                }
            } else if (isMsmePhoneVip) {
                c.Priority = 'High';
                if (String.isBlank(c.SLA_Tier__c) || c.SLA_Tier__c == TIER_STANDARD) {
                    c.SLA_Tier__c = TIER_PRIORITY_GOLD;
                }
                c.Auto_Priority_Applied__c = true;
            } else if (String.isBlank(c.SLA_Tier__c)) {
                c.SLA_Tier__c = TIER_STANDARD;
            }
        }
    }

    private static String findRegulatoryKeyword(String lowerText) {
        if (String.isBlank(lowerText)) {
            return null;
        }
        for (String kw : REGULATORY_KEYWORDS) {
            if (lowerText.contains(kw)) {
                return kw;
            }
        }
        return null;
    }

    /**
     * @description Assigns EntitlementId in bulk using a single SOQL query per trigger invocation.
     */
    private static void assignEntitlementsInBulk(List<Case> newList) {
        List<Case> casesNeedingEntitlement = new List<Case>();
        Set<Id> accountIds = new Set<Id>();

        for (Case c : newList) {
            if (c.EntitlementId == null) {
                casesNeedingEntitlement.add(c);
                if (c.AccountId != null) {
                    accountIds.add(c.AccountId);
                }
            }
        }

        if (casesNeedingEntitlement.isEmpty()) {
            return;
        }

        Date today = Date.today();
        List<Entitlement> entitlements = [
            SELECT Id, AccountId, Name, StartDate, EndDate
            FROM Entitlement
            WHERE (AccountId IN :accountIds OR Name = :DEFAULT_ENTITLEMENT_NAME)
            ORDER BY CreatedDate DESC
        ];

        Map<Id, Id> accountToEntitlementMap = new Map<Id, Id>();
        Id defaultEntitlementId = null;

        for (Entitlement ent : entitlements) {
            Boolean isWithinDates = (ent.StartDate == null || ent.StartDate <= today)
                && (ent.EndDate == null || ent.EndDate >= today);
            if (!isWithinDates) {
                continue;
            }
            if (ent.AccountId != null && accountIds.contains(ent.AccountId) && !accountToEntitlementMap.containsKey(ent.AccountId)) {
                accountToEntitlementMap.put(ent.AccountId, ent.Id);
            }
            if (ent.Name == DEFAULT_ENTITLEMENT_NAME && defaultEntitlementId == null) {
                defaultEntitlementId = ent.Id;
            }
        }

        for (Case c : casesNeedingEntitlement) {
            if (c.AccountId != null && accountToEntitlementMap.containsKey(c.AccountId)) {
                c.EntitlementId = accountToEntitlementMap.get(c.AccountId);
            } else if (defaultEntitlementId != null) {
                c.EntitlementId = defaultEntitlementId;
            }
        }
    }

    /**
     * @description Computes Handling_Time_Minutes__c and First_Contact_Resolved__c when transitioning to Closed.
     */
    private static void populateClosureMetrics(List<Case> newList, Map<Id, Case> oldMap) {
        Datetime nowTime = System.now();

        for (Case c : newList) {
            Case oldCase = oldMap.get(c.Id);
            Boolean justClosed = (c.Status == 'Closed' && oldCase != null && oldCase.Status != 'Closed');
            if (!justClosed) {
                continue;
            }

            if (c.Handling_Time_Minutes__c == null) {
                Datetime startTime = (c.CreatedDate != null) ? c.CreatedDate : nowTime;
                Long elapsedMillis = Math.max(60000L, nowTime.getTime() - startTime.getTime());
                c.Handling_Time_Minutes__c = Decimal.valueOf(elapsedMillis).divide(60000, 2);
            }

            Boolean wasEscalated = String.isNotBlank(c.Escalation_Reason__c)
                || oldCase.Status == 'Escalated'
                || c.SLA_Tier__c == TIER_REGULATORY;

            if (!wasEscalated) {
                c.First_Contact_Resolved__c = true;
            }
        }
    }

    /**
     * @description Creates compliance audit Tasks in bulk for newly flagged Regulatory Escalation cases.
     *              Safely falls back to running user if Case Owner is a Queue (since Tasks cannot be owned by Queues).
     */
    private static void createRegulatoryAuditTasks(List<Case> newList, Map<Id, Case> oldMap) {
        List<Task> auditTasks = new List<Task>();
        Id fallbackUserId = UserInfo.getUserId();

        for (Case c : newList) {
            if (processedAuditCaseIds.contains(c.Id)) {
                continue;
            }

            Case oldCase = (oldMap != null) ? oldMap.get(c.Id) : null;
            Boolean isNewlyRegulatory = (c.SLA_Tier__c == TIER_REGULATORY && c.Auto_Priority_Applied__c == true)
                && (oldCase == null || oldCase.SLA_Tier__c != TIER_REGULATORY);

            if (!isNewlyRegulatory) {
                continue;
            }

            processedAuditCaseIds.add(c.Id);

            Id taskOwnerId = (c.OwnerId != null && String.valueOf(c.OwnerId).startsWith('005'))
                ? c.OwnerId
                : fallbackUserId;

            auditTasks.add(new Task(
                WhatId = c.Id,
                OwnerId = taskOwnerId,
                Subject = 'Regulatory Compliance Review: ' + (c.CaseNumber != null ? c.CaseNumber : c.Subject),
                Priority = 'High',
                Status = 'Not Started',
                ActivityDate = Date.today(),
                Description = 'Auto-generated by CaseTriggerHandler. Reason: ' + c.Escalation_Reason__c
            ));
        }

        if (!auditTasks.isEmpty()) {
            Database.insert(auditTasks, false);
        }
    }

    /**
     * @description Completes open 'First Response' CaseMilestones in bulk when agents move Cases out of New.
     */
    private static void completeFirstResponseMilestones(List<Case> newList, Map<Id, Case> oldMap) {
        Set<Id> respondedCaseIds = new Set<Id>();

        for (Case c : newList) {
            Case oldCase = oldMap.get(c.Id);
            if (oldCase != null && oldCase.Status == 'New' && c.Status != 'New') {
                respondedCaseIds.add(c.Id);
            }
        }

        if (respondedCaseIds.isEmpty()) {
            return;
        }

        List<CaseMilestone> milestonesToComplete = [
            SELECT Id, CompletionDate
            FROM CaseMilestone
            WHERE CaseId IN :respondedCaseIds
              AND IsCompleted = false
              AND MilestoneType.Name = :FIRST_RESPONSE_MILESTONE
        ];

        if (milestonesToComplete.isEmpty()) {
            return;
        }

        Datetime completionTime = System.now();
        for (CaseMilestone cm : milestonesToComplete) {
            cm.CompletionDate = completionTime;
        }

        Database.update(milestonesToComplete, false);
    }
}
