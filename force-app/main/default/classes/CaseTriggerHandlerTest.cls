/**
 * @description Unit and bulk (200-record) test suite for CaseTrigger and CaseTriggerHandler.
 *              Verifies regulatory keyword auto-escalation, MSME VIP phone priority, bulk Entitlement
 *              linking, closure metrics (FCR & handling time), audit Task generation, and governor limits.
 */
@IsTest
private class CaseTriggerHandlerTest {
    @TestSetup
    static void setupTestData() {
        Account patnaCustomer = new Account(
            Name = 'Patna Gold & MSME Customer',
            BillingCity = 'Patna',
            BillingState = 'Bihar'
        );
        insert patnaCustomer;

        Contact customerContact = new Contact(
            FirstName = 'Ananya',
            LastName = 'Verma',
            Email = 'ananya.verma@patnanbfc.test',
            AccountId = patnaCustomer.Id
        );
        insert customerContact;

        Entitlement standardEntitlement = new Entitlement(
            Name = CaseTriggerHandler.DEFAULT_ENTITLEMENT_NAME,
            AccountId = patnaCustomer.Id,
            StartDate = Date.today().addDays(-10),
            EndDate = Date.today().addDays(365)
        );
        insert standardEntitlement;
    }

    @IsTest
    static void testRegulatoryEscalationAndAuditTask() {
        Account acc = [SELECT Id FROM Account LIMIT 1];
        Contact con = [SELECT Id FROM Contact LIMIT 1];

        Case regulatoryCase = new Case(
            AccountId = acc.Id,
            ContactId = con.Id,
            Origin = 'Email',
            Status = 'New',
            Priority = 'Low',
            Loan_Account_Number__c = '  pat-gl-2026-0091  ',
            Loan_Product_Type__c = 'Gold Loan',
            Branch_Location__c = 'Patna - Boring Road',
            Subject = 'Unauthorized deduction - escalating to RBI Ombudsman',
            Description = 'Customer reports unauthorized EMI debit twice.'
        );

        Test.startTest();
        insert regulatoryCase;
        Test.stopTest();

        Case inserted = [
            SELECT Priority, SLA_Tier__c, Auto_Priority_Applied__c, EntitlementId,
                   Loan_Account_Number__c, Escalation_Reason__c
            FROM Case
            WHERE Id = :regulatoryCase.Id
        ];

        System.assertEquals('High', inserted.Priority, 'Regulatory case must elevate to High priority.');
        System.assertEquals(CaseTriggerHandler.TIER_REGULATORY, inserted.SLA_Tier__c, 'SLA Tier must be Regulatory Escalation.');
        System.assertEquals(true, inserted.Auto_Priority_Applied__c, 'Auto priority flag must be set.');
        System.assertEquals('PAT-GL-2026-0091', inserted.Loan_Account_Number__c, 'Loan account must be trimmed & uppercased.');
        System.assertNotEquals(null, inserted.EntitlementId, 'Active Entitlement must be linked automatically.');

        List<Task> auditTasks = [SELECT Id, Priority, Subject FROM Task WHERE WhatId = :regulatoryCase.Id];
        System.assertEquals(1, auditTasks.size(), 'One regulatory compliance audit Task must be created.');
        System.assertEquals('High', auditTasks[0].Priority);
    }

    @IsTest
    static void testMsmePhoneVipAndFirstContactResolution() {
        Account acc = [SELECT Id FROM Account LIMIT 1];

        Case msmeCase = new Case(
            AccountId = acc.Id,
            Origin = 'Phone',
            Status = 'New',
            Priority = 'Medium',
            Loan_Product_Type__c = 'MSME Business Loan',
            Subject = 'Need sanction letter copy for MSME working capital',
            Description = 'Branch walk-in follow-up call.'
        );

        Test.startTest();
        insert msmeCase;

        msmeCase.Status = 'Working';
        update msmeCase;

        msmeCase.Status = 'Closed';
        update msmeCase;
        Test.stopTest();

        Case closedCase = [
            SELECT Priority, SLA_Tier__c, Auto_Priority_Applied__c,
                   First_Contact_Resolved__c, Handling_Time_Minutes__c
            FROM Case
            WHERE Id = :msmeCase.Id
        ];

        System.assertEquals('High', closedCase.Priority, 'MSME Phone cases should elevate to High.');
        System.assertEquals(CaseTriggerHandler.TIER_PRIORITY_GOLD, closedCase.SLA_Tier__c);
        System.assertEquals(true, closedCase.Auto_Priority_Applied__c);
        System.assertEquals(true, closedCase.First_Contact_Resolved__c, 'Non-escalated closed case must be marked FCR.');
        System.assert(closedCase.Handling_Time_Minutes__c >= 1, 'Handling time must be calculated on closure.');
    }

    @IsTest
    static void testBulkInsertAndBulkUpdate200Records() {
        Account acc = [SELECT Id FROM Account LIMIT 1];
        List<Case> bulkCases = new List<Case>();

        for (Integer i = 0; i < 200; i++) {
            Boolean isRegulatory = (Math.mod(i, 4) == 0);
            bulkCases.add(new Case(
                AccountId = acc.Id,
                Origin = (Math.mod(i, 2) == 0) ? 'Web' : 'Email',
                Status = 'New',
                Priority = 'Low',
                Loan_Account_Number__c = ' pat-bulk-' + String.valueOf(i) + ' ',
                Loan_Product_Type__c = 'Personal Loan',
                Branch_Location__c = 'Patna - Kankarbagh',
                Subject = isRegulatory
                    ? 'Fraud alert on loan account #' + i
                    : 'EMI schedule inquiry #' + i,
                Description = 'Bulk test record ' + i
            ));
        }

        Test.startTest();
        insert bulkCases;

        Integer queriesAfterInsert = Limits.getQueries();
        Integer dmlAfterInsert = Limits.getDmlStatements();

        for (Case c : bulkCases) {
            c.Status = 'Working';
        }
        update bulkCases;

        for (Case c : bulkCases) {
            c.Status = 'Closed';
        }
        update bulkCases;

        Integer totalQueries = Limits.getQueries();
        Integer totalDml = Limits.getDmlStatements();
        Test.stopTest();

        System.assert(queriesAfterInsert < 25, 'Bulk insert should stay well below SOQL governor limit. Used: ' + queriesAfterInsert);
        System.assert(dmlAfterInsert < 15, 'Bulk insert should stay well below DML governor limit. Used: ' + dmlAfterInsert);
        System.assert(totalQueries < 50, 'Full bulk insert + 2 bulk updates must stay well below 100 SOQL limit. Used: ' + totalQueries);
        System.assert(totalDml < 30, 'Full bulk lifecycle must stay well below 150 DML limit. Used: ' + totalDml);

        List<Case> queriedCases = [
            SELECT Priority, SLA_Tier__c, EntitlementId, First_Contact_Resolved__c, Handling_Time_Minutes__c
            FROM Case
            WHERE Id IN :bulkCases
        ];
        System.assertEquals(200, queriedCases.size(), 'All 200 cases must be persisted.');

        Integer regulatoryCount = 0;
        Integer fcrCount = 0;
        for (Case c : queriedCases) {
            System.assertNotEquals(null, c.EntitlementId, 'Every bulk case must receive an Entitlement.');
            System.assertNotEquals(null, c.Handling_Time_Minutes__c, 'Every closed case must calculate handling time.');
            if (c.SLA_Tier__c == CaseTriggerHandler.TIER_REGULATORY) {
                regulatoryCount++;
                System.assertEquals('High', c.Priority);
                System.assertEquals(false, c.First_Contact_Resolved__c);
            } else if (c.First_Contact_Resolved__c) {
                fcrCount++;
            }
        }

        System.assertEquals(50, regulatoryCount, 'Exactly 50 of 200 records should be regulatory escalations.');
        System.assertEquals(150, fcrCount, 'Remaining 150 non-escalated records should be marked FCR.');

        Integer auditTaskCount = [SELECT COUNT() FROM Task WHERE WhatId IN :bulkCases];
        System.assertEquals(50, auditTaskCount, 'Exactly 50 regulatory audit tasks should be bulk inserted.');
    }

    @IsTest
    static void testBypassAndDefaultEntitlementFallback() {
        CaseTriggerHandler.bypassTrigger = true;
        Case bypassed = new Case(
            Origin = 'Web',
            Status = 'New',
            Priority = 'Low',
            Subject = 'RBI test while bypassed'
        );
        insert bypassed;
        CaseTriggerHandler.bypassTrigger = false;

        Case reQueriedBypassed = [SELECT Priority, Auto_Priority_Applied__c FROM Case WHERE Id = :bypassed.Id];
        System.assertEquals('Low', reQueriedBypassed.Priority, 'Bypass flag should skip trigger logic.');
        System.assertEquals(false, reQueriedBypassed.Auto_Priority_Applied__c);

        // Test fallback entitlement lookup without AccountId
        Case noAccountCase = new Case(
            Origin = 'Web',
            Status = 'New',
            Priority = 'Medium',
            Subject = 'General NOC inquiry'
        );
        insert noAccountCase;

        Case result = [SELECT EntitlementId, SLA_Tier__c FROM Case WHERE Id = :noAccountCase.Id];
        System.assertNotEquals(null, result.EntitlementId, 'Default Patna NBFC entitlement should apply without AccountId.');
        System.assertEquals(CaseTriggerHandler.TIER_STANDARD, result.SLA_Tier__c);
    }
}
