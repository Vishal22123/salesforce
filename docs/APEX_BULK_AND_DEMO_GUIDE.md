# Apex Bulkification Explanation & Demo Video Guide

## Part A: How `CaseTrigger` & `CaseTriggerHandler` Handle Bulk Updates (200+ Records)

When Salesforce performs a bulk DML operation (e.g., Data Loader inserting or updating 200 Cases at once), triggers fire with up to **200 records in `Trigger.new`**. If a trigger executes SOQL queries or DML statements inside a `for` loop, it immediately breaches Salesforce Governor Limits (`100 SOQL queries` or `150 DML statements` per transaction).

Here is how `CaseTriggerHandler` guarantees **O(1) SOQL and O(1) DML** regardless of whether 1 or 200 records are processed:

1. **Thin Trigger + Operation Dispatcher**:
   - `CaseTrigger.trigger` contains zero business logic and delegates directly to `CaseTriggerHandler.run(Trigger.operationType, Trigger.new, Trigger.oldMap)`.
2. **In-Memory Normalization & Rule Evaluation (`0 SOQL`, `0 DML`)**:
   - `normalizeLoanAccountNumbers()` and `applyPriorityAndSlaRules()` iterate over `Trigger.new` using pure in-memory String/Enum checks (checking regulatory keywords like `rbi`, `ombudsman`, `fraud`, `unauthorized`, `legal`, `foreclosure dispute` and MSME Phone VIP criteria).
3. **Collect-Query-Map Pattern for Entitlements (`1 SOQL` per trigger batch)**:
   - `assignEntitlementsInBulk()` first loops over `newList` to collect all unique `AccountId`s into a `Set<Id> accountIds` for Cases missing `EntitlementId`.
   - It executes **one single SOQL query** (`WHERE AccountId IN :accountIds OR Name = :DEFAULT_ENTITLEMENT_NAME`), builds a `Map<Id, Id> accountToEntitlementMap`, and assigns `EntitlementId` in memory during `before insert` / `before update` (so **0 extra DML** is needed to save `EntitlementId`!).
4. **Delta Checking & Closure Metrics on `Before Update` (`0 SOQL`, `0 DML`)**:
   - `populateClosureMetrics()` compares `c.Status != oldMap.get(c.Id).Status` so calculations only run on records actually transitioning to `Closed`.
5. **Bulk Collection & `Database.insert` / `Database.update` in `After` Context**:
   - `createRegulatoryAuditTasks()` collects all audit `Task` objects into `List<Task> auditTasks` and executes **one single `Database.insert(auditTasks, false)`** outside the loop. It also checks `String.valueOf(c.OwnerId).startsWith('005')` so Queue-owned Cases safely assign the audit Task to `UserInfo.getUserId()` instead of failing with a Queue Task owner error.
   - `completeFirstResponseMilestones()` gathers `Set<Id> respondedCaseIds`, runs **one SOQL query** on `CaseMilestone`, sets `CompletionDate = System.now()` in memory, and performs **one `Database.update(milestonesToComplete, false)`**.
6. **Recursion & Test Verification**:
   - `processedAuditCaseIds` prevents duplicate audit Task creation across re-entrant trigger invocations in the same transaction.
   - `CaseTriggerHandlerTest.testBulkInsertAndBulkUpdate200Records` inserts 200 Cases and performs two 200-record updates (`Working` -> `Closed`) inside `Test.startTest()`/`Test.stopTest()`, asserting `Limits.getQueries() < 50` and `Limits.getDmlStatements() < 30`.

---

## Part B: 5-Minute Demo Video Script & Screenshot Checklist

### Required Screenshots to Capture
1. **Case Support Processes & Record Types** (Setup -> Support Processes & Object Manager -> Case -> Record Types).
2. **Queues, Assignment Rule & Escalation Rule** (Setup -> Queues / Case Assignment Rules / Escalation Rules).
3. **Omni-Channel Utility Bar & Routing Config** (Service Console bottom-left Omni-Channel widget receiving a routed Case).
4. **Entitlement Process & Live SLA Milestone Countdown** (Case Record Page showing `First Response` & `Case Resolution` timers).
5. **Knowledge Base (16 Articles) & Suggested Articles Panel** on Case Record Page.
6. **Flow Builder** showing `Case_Ack_Email_and_Followup_Task` and `Case_Closure_CSAT_Survey_Invite`.
7. **Apex Test Execution** showing `CaseTriggerHandlerTest` passing with >= 85% coverage and 200-record bulk test.
8. **Service Command Center Dashboard** showing Open Cases, SLA Breaches, FCR %, Avg Handling Time, and CSAT by Agent.

### Demo Video Walkthrough (3–5 Minutes)
1. **0:00 – 0:45 | Problem & Intake**: Open `web-to-case/patna-nbfc-support.html`, submit a Gold Loan EMI complaint mentioning `"RBI Ombudsman"` -> show the new Case in Service Console.
2. **0:45 – 1:45 | Automation & Routing**: Point out that `CaseTriggerHandler` automatically elevated Priority to `High`, set `SLA_Tier__c = Regulatory Escalation`, linked the active `Entitlement`, and created a compliance audit `Task`; show Assignment Rule placed it in `Patna Escalation L2 Queue`, and Flow created the follow-up Task & sent the Acknowledgement Email.
3. **1:45 – 2:45 | Agent Console, Knowledge & Milestones**: Accept the Case via Omni-Channel, show the `Milestones` countdown widget and `Suggested Knowledge Articles` on the right panel, attach an article, move Status from `New` -> `Working` (completing `First Response` milestone), then `Closed`.
4. **2:45 – 3:30 | Stretch CSAT & Dashboard**: Submit the `Patna NBFC CSAT Survey` screen flow on the closed Case, refresh `Patna NBFC Service Command Center` dashboard, and highlight all 5 KPIs.
5. **3:30 – 4:30 | Apex Bulk Test**: Open Developer Console / VS Code -> run `CaseTriggerHandlerTest` -> show 100% pass and explain the 200-record bulkification pattern.
