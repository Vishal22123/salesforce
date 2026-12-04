// Run via: sf apex run --file scripts/apex/seedOrgData.apex --target-org patna-nbfc
// Seeds Accounts, Contacts, Entitlements, Sample Cases across all channels, and CSAT Responses.

Account acc1 = new Account(Name = 'Magadh Retail Traders Pvt Ltd', BillingCity = 'Patna', BillingState = 'Bihar');
Account acc2 = new Account(Name = 'Rajesh Kumar Sinha (Gold Loan)', BillingCity = 'Patna', BillingState = 'Bihar');
Account acc3 = new Account(Name = 'Kankarbagh Agro MSME', BillingCity = 'Patna', BillingState = 'Bihar');
insert new List<Account>{ acc1, acc2, acc3 };

Contact con1 = new Contact(FirstName = 'Suresh', LastName = 'Prasad', Email = 'suresh.prasad@magadhtraders.example.com', Phone = '9835011223', AccountId = acc1.Id);
Contact con2 = new Contact(FirstName = 'Rajesh', LastName = 'Sinha', Email = 'rajesh.sinha@example.com', Phone = '9835044556', AccountId = acc2.Id);
Contact con3 = new Contact(FirstName = 'Meena', LastName = 'Devi', Email = 'meena.devi@kankarbaghagro.example.com', Phone = '9835077889', AccountId = acc3.Id);
insert new List<Contact>{ con1, con2, con3 };

// Link active Entitlement Process if configured in org
List<SlaProcess> slaProcesses = [SELECT Id FROM SlaProcess WHERE Name LIKE '%Patna NBFC%' AND IsActive = true LIMIT 1];
Id slaProcessId = slaProcesses.isEmpty() ? null : slaProcesses[0].Id;

List<Entitlement> entitlements = new List<Entitlement>{
    new Entitlement(
        Name = CaseTriggerHandler.DEFAULT_ENTITLEMENT_NAME,
        AccountId = acc1.Id,
        SlaProcessId = slaProcessId,
        StartDate = Date.today().addDays(-30),
        EndDate = Date.today().addDays(365)
    ),
    new Entitlement(
        Name = 'Patna Gold Loan Entitlement',
        AccountId = acc2.Id,
        SlaProcessId = slaProcessId,
        StartDate = Date.today().addDays(-30),
        EndDate = Date.today().addDays(365)
    ),
    new Entitlement(
        Name = 'Patna MSME Priority Entitlement',
        AccountId = acc3.Id,
        SlaProcessId = slaProcessId,
        StartDate = Date.today().addDays(-30),
        EndDate = Date.today().addDays(365)
    )
};
insert entitlements;

Map<String, Id> rtMap = new Map<String, Id>();
for (RecordType rt : [SELECT Id, DeveloperName FROM RecordType WHERE SObjectType = 'Case']) {
    rtMap.put(rt.DeveloperName, rt.Id);
}

Database.DMLOptions assignDml = new Database.DMLOptions();
assignDml.assignmentRuleHeader.useDefaultRule = true;

List<Case> sampleCases = new List<Case>{
    new Case(
        RecordTypeId = rtMap.get('EMI_Payment_Issue'),
        AccountId = acc2.Id,
        ContactId = con2.Id,
        Origin = 'Email',
        Status = 'New',
        Priority = 'Medium',
        Loan_Account_Number__c = 'pat-gl-2026-0142',
        Loan_Product_Type__c = 'Gold Loan',
        Branch_Location__c = 'Patna - Boring Road',
        Subject = 'Unauthorized NACH double debit on Gold Loan EMI',
        Description = 'EMI deducted twice on 02-Dec-2026; threatening RBI Ombudsman escalation.'
    ),
    new Case(
        RecordTypeId = rtMap.get('Loan_Disbursement_Query'),
        AccountId = acc3.Id,
        ContactId = con3.Id,
        Origin = 'Phone',
        Status = 'New',
        Priority = 'Medium',
        Loan_Account_Number__c = 'pat-msme-2026-0881',
        Loan_Product_Type__c = 'MSME Business Loan',
        Branch_Location__c = 'Patna - Kankarbagh',
        Subject = 'MSME working capital disbursement pending after NACH mandate',
        Description = 'Called Patna helpline regarding disbursement delay.'
    ),
    new Case(
        RecordTypeId = rtMap.get('KYC_Compliance_Request'),
        AccountId = acc1.Id,
        ContactId = con1.Id,
        Origin = 'Web',
        Status = 'New',
        Priority = 'Low',
        Loan_Account_Number__c = 'pat-pl-2026-0309',
        Loan_Product_Type__c = 'Personal Loan',
        Branch_Location__c = 'Patna - Bailey Road',
        Subject = 'CKYC Aadhaar re-verification document uploaded',
        Description = 'Submitted masked Aadhaar XML for annual re-KYC.'
    ),
    new Case(
        RecordTypeId = rtMap.get('General_Customer_Inquiry'),
        AccountId = acc2.Id,
        ContactId = con2.Id,
        Origin = 'Web',
        Status = 'New',
        Priority = 'Low',
        Loan_Account_Number__c = 'pat-gl-2026-0055',
        Loan_Product_Type__c = 'Gold Loan',
        Branch_Location__c = 'Patna - Boring Road',
        Subject = 'Duplicate NOC and gold vault release hours',
        Description = 'Requesting duplicate NOC and Boring Road vault timings.'
    )
};

for (Case c : sampleCases) {
    c.setOptions(assignDml);
}
insert sampleCases;

// Close one general inquiry to populate FCR, Handling Time, and CSAT Dashboard metrics
Case closedSample = sampleCases[3];
closedSample.Status = 'Closed';
closedSample.CSAT_Score__c = 5;
closedSample.CSAT_Submitted__c = true;
update closedSample;

insert new CSAT_Response__c(
    Case__c = closedSample.Id,
    Agent__c = UserInfo.getUserId(),
    Rating__c = 5,
    Resolution_Satisfactory__c = true,
    Comments__c = 'Quick NOC confirmation and clear Patna branch timings.'
);

System.debug('Seeded Patna NBFC Service Cloud sample records successfully.');
