# Process Document — Magadh FinCorp NBFC (Patna) Service Cloud Automation

## 1. Business Problem & Solution Overview

**Magadh FinCorp NBFC Ltd. (Patna)** previously handled borrower support requests across Email, Phone, and Web forms in shared inboxes without prioritization, SLA tracking, or structured routing. As a result, high-risk complaints (unauthorized EMI deductions, delayed MSME disbursements, and RBI Ombudsman threats) missed target response windows.

This Service Cloud implementation establishes an end-to-end automated service desk:
- **Multi-Channel Intake**: Web-to-Case HTML portal (`web-to-case/patna-nbfc-support.html`), Email-to-Case, and Phone Case logging.
- **Structured Taxonomy**: 4 Support Processes & 4 Case Record Types tailored to NBFC operations.
- **Automated Routing & Omni-Channel**: 5 specialist Queues with Case Assignment Rules, Escalation Rules, and Omni-Channel (`MOST_AVAILABLE`, capacity weight `2.0`).
- **SLA Governance**: Entitlement Process (`Patna NBFC Standard SLA`) tracking `First Response` (30 min High / 120 min Standard) and `Case Resolution` (4 hr High / 24 hr Medium / 48 hr Low).
- **Flow Automation**: Instant Acknowledgement Email + prioritized Follow-up Task on Case creation; automated CSAT Survey invitation on Case closure.
- **Apex Business Rule**: Bulkified `CaseTrigger` + `CaseTriggerHandler` enforcing regulatory keyword escalation, MSME Phone VIP priority, bulk Entitlement assignment, closure metrics (`First_Contact_Resolved__c`, `Handling_Time_Minutes__c`), and audit Task creation.
- **Knowledge & Analytics**: 16 NBFC Knowledge Articles surfaced via Suggested Articles on the 3-column Service Console Case page, plus a 5-widget Executive Service Dashboard.

---

## 2. Case Taxonomy (Support Processes & Record Types)

| Record Type | Label | Support Process | Primary Queue |
| :--- | :--- | :--- | :--- |
| `Loan_Disbursement_Query` | Loan Disbursement Query | `NBFC_Loan_Support_Process` | `Patna Loan Support Queue` |
| `EMI_Payment_Issue` | EMI & Payment Issue | `EMI_Repayment_Dispute_Process` | `Patna EMI & Collections Queue` |
| `KYC_Compliance_Request` | KYC & Compliance Request | `KYC_Onboarding_Support_Process` | `Patna KYC & Compliance Queue` |
| `General_Customer_Inquiry` | General Customer Inquiry | `General_Inquiry_Process` | `Patna General Support Queue` |

---

## 3. Channel Intake Architecture

```mermaid
flowchart LR
    Web["Web-to-Case HTML Form"] --> CaseIntake["Salesforce Case Intake"]
    Email["Email-to-Case (support@magadhfincorp...)"] --> CaseIntake
    Phone["Phone / Branch Walk-In"] --> CaseIntake
    CaseIntake --> Trigger["CaseTrigger (Before/After)"]
    Trigger --> Assign["Case Assignment Rules"]
    Assign --> Queues["5 Patna Specialist Queues"]
    Queues --> Omni["Omni-Channel Routing"]
    CaseIntake --> FlowAck["Flow: Ack Email & Follow-up Task"]
    CaseIntake --> Entitlement["Entitlement & SLA Milestones"]
    Entitlement --> Escalation["Escalation Rule -> L2 Queue"]
```

---

## 4. Routing, Omni-Channel & Escalation Matrix

### 4.1 Assignment Rules (`Case.assignmentRules-meta.xml`)
1. `SLA_Tier__c = 'Regulatory Escalation'` -> **Patna Escalation L2 Queue**
2. `RecordType = 'KYC & Compliance Request'` -> **Patna KYC & Compliance Queue**
3. `RecordType = 'EMI & Payment Issue'` -> **Patna EMI & Collections Queue**
4. `RecordType = 'Loan Disbursement Query'` OR `Loan_Product_Type__c IN ('Gold Loan', 'MSME Business Loan')` -> **Patna Loan Support Queue**
5. Fallback (`Origin IN ('Web', 'Email', 'Phone')`) -> **Patna General Support Queue**

### 4.2 Escalation Rules (`Case.escalationRules-meta.xml`)
- **High Priority & Not Closed**: Escalates after **30 minutes** from Case Creation to **Patna Escalation L2 Queue** and notifies owner.
- **Medium Priority & Still New**: Escalates after **120 minutes** from Case Creation to **Patna Escalation L2 Queue** and notifies owner.

### 4.3 Omni-Channel Configuration
- **Service Channel**: `Case_Channel` (`Case`)
- **Routing Config**: `NBFC_Case_Omni_Routing` (Model: `MOST_AVAILABLE`, Capacity Weight: `2.0`, Priority: `1`)
- **Presence Statuses**: `Available - Case Support`, `Busy - On Call / Training`

---

## 5. Entitlements & SLA Milestone Matrix

| Priority | First Response Target | Case Resolution Target | Auto-Completion / Exit |
| :--- | :--- | :--- | :--- |
| **High** (incl. Regulatory & MSME Phone) | **30 Minutes** | **4 Hours (240 min)** | `First Response` auto-completes via `CaseTriggerHandler` when Status moves from `New` |
| **Medium** | **120 Minutes** | **24 Hours (1440 min)** | Exits Entitlement Process when `IsClosed = true` |
| **Low** | **120 Minutes** | **48 Hours (2880 min)** | Exits Entitlement Process when `IsClosed = true` |

---

## 6. Flow Automation & Stretch CSAT Survey

1. **`Case_Ack_Email_and_Followup_Task` (Record-Triggered After Create)**:
   - Sends customer acknowledgement email via `emailSimple` if `ContactEmail` or `SuppliedEmail` exists.
   - Checks `BEGINS(OwnerId, "005")` before creating a `Task` so Queue-owned cases assign the follow-up Task safely to `CreatedById` without `FIELD_INTEGRITY_EXCEPTION`.
2. **`Case_Closure_CSAT_Survey_Invite` (Record-Triggered After Update to Closed)**:
   - Emails post-closure CSAT survey invite to the customer.
3. **`Patna_NBFC_CSAT_Survey` (Screen Flow)**:
   - Embedded on the Case Lightning Record Page (`NBFC_Service_Case_Record_Page`); writes a `CSAT_Response__c` record linked to both `Case__c` and `Agent__c` and syncs `CSAT_Score__c` on `Case`.

---

## 7. Knowledge Base Governance

- **16 NBFC Articles** stored in `data/knowledge_articles.csv` covering Gold Loan LTV, MSME disbursement timelines, NACH bounce resolution, foreclosure fees, CKYC/Aadhaar e-KYC, NOC & Form 35, RBI Ombudsman escalation, JLG rules, fraud freeze protocol, Patna branch timings, moratoriums, e-Mandate updates, and TDS Form 15G/15H.
- Embedded on `NBFC_Service_Case_Record_Page` via `forceKnowledge:articleSearch` so agents immediately see suggested articles matching Case Subject/Description.

---

## 8. Service Dashboard KPIs (`Patna NBFC Service Command Center`)

1. **Open Cases by Queue & Priority** (Stacked Bar)
2. **SLA Milestone Breaches** (Column — `CaseMilestone.IsViolated = true`)
3. **First Contact Resolution (FCR) Rate %** (Metric Gauge)
4. **Average Handling Time (Minutes) by Agent** (Bar)
5. **CSAT Score by Agent (Stretch)** (Bar)
