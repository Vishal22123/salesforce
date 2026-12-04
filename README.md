# Magadh FinCorp NBFC (Patna) — Salesforce Service Cloud Automation

Complete Salesforce DX (`sfdx`) solution automating omnichannel case intake, SLA milestone tracking, Knowledge Management, Flow notifications, bulkified Apex triage, executive KPI dashboards, and post-closure CSAT surveys for a Patna-based NBFC.

## Project Structure

```text
patna-nbfc-service-cloud/
├── sfdx-project.json
├── config/project-scratch-def.json
├── manifest/package.xml
├── force-app/main/default/
│   ├── objects/
│   │   ├── Case/
│   │   │   ├── fields/              # 10 custom NBFC Case fields
│   │   │   ├── businessProcesses/   # 4 Support Processes
│   │   │   └── recordTypes/         # 4 Case Record Types
│   │   └── CSAT_Response__c/        # Stretch CSAT custom object + 5 fields
│   ├── queues/                      # 5 Patna Specialist Queues
│   ├── assignmentRules/             # Case.assignmentRules-meta.xml
│   ├── escalationRules/             # Case.escalationRules-meta.xml
│   ├── serviceChannels/             # Omni-Channel Case_Channel
│   ├── routingConfigs/              # NBFC_Case_Omni_Routing
│   ├── servicePresenceStatuses/     # Available & Busy statuses
│   ├── entitlementProcesses/        # Patna NBFC Standard SLA
│   ├── flows/                       # Ack Email + Task, Closure CSAT Invite, CSAT Screen Flow
│   ├── flexipages/                  # 3-column Case Record Page (Milestones + Knowledge + CSAT)
│   ├── triggers/                    # CaseTrigger
│   ├── classes/                     # CaseTriggerHandler & CaseTriggerHandlerTest (200-record bulk test)
│   ├── reports/PatnaNBFCServiceReports/
│   └── dashboards/PatnaNBFCServiceDashboards/
├── data/knowledge_articles.csv      # 16 Patna NBFC Knowledge Base articles
├── web-to-case/patna-nbfc-support.html
├── scripts/apex/seedOrgData.apex    # Sample Accounts, Contacts, Entitlements, Cases & CSAT
└── docs/
    ├── PROCESS_DOCUMENT.md
    └── APEX_BULK_AND_DEMO_GUIDE.md
```

## Developer Org Setup & Deployment Steps

### 1. Pre-Deployment Manual Toggles in Developer Org
Before deploying `force-app` to a fresh Salesforce Developer Org:
1. **Enable Knowledge**: Setup -> Knowledge Settings -> Enable Lightning Knowledge.
2. **Enable Entitlements & Milestones**: Setup -> Entitlement Settings -> Enable Entitlement Management. Then go to Setup -> Milestones and create two Milestone Types named exactly:
   - `First Response`
   - `Case Resolution`
3. **Enable Omni-Channel**: Setup -> Omni-Channel Settings -> Check **Enable Omni-Channel**.
4. **Enable Email-to-Case**: Setup -> Email-to-Case -> Enable Email-to-Case & On-Demand Service -> Create routing address `support-patna@magadhfincorp.example.com` and verify the generated Salesforce Email Service address by forwarding a test email from Gmail/Outlook.

### 2. Deploy Metadata with Salesforce CLI (`sf`)
```bash
# Authenticate to your Developer Org
sf org login web --alias patna-nbfc

# Deploy metadata
sf project deploy start --manifest manifest/package.xml --target-org patna-nbfc

# Run Apex Tests (verifies >= 85% coverage & 200-record bulk governor limits)
sf apex run test --class-names CaseTriggerHandlerTest --result-format human --code-coverage --target-org patna-nbfc
```

### 3. Post-Deployment Activation
1. **Activate Entitlement Process**: Setup -> Entitlement Processes -> Open `Patna NBFC Standard SLA` -> Ensure **Active** is checked.
2. **Assign Case Page**: Setup -> Object Manager -> Case -> Lightning Record Pages -> Activate `NBFC Service Case Record Page` as Org Default (or Service Console App Default).
3. **Import 16 Knowledge Articles**: Use Setup -> Data Import Wizard (or `sf data import` / Salesforce Inspector) with `data/knowledge_articles.csv`, then Publish all 16 articles.
4. **Configure Web-to-Case**: Setup -> Web-to-Case -> Enable Web-to-Case -> Replace `orgid` and `00N...` custom field IDs in `web-to-case/patna-nbfc-support.html`.
5. **Seed Sample Data**:
   ```bash
   sf apex run --file scripts/apex/seedOrgData.apex --target-org patna-nbfc
   ```
6. **Verify Dashboard**: App Launcher -> Dashboards -> **Patna NBFC Service Command Center**.
