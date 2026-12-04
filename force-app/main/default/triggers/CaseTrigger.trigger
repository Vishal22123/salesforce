/**
 * @description Thin trigger on Case delegating all business logic to CaseTriggerHandler.
 *              Supports bulk operations (200+ records) without governor limit violations.
 */
trigger CaseTrigger on Case (before insert, before update, after insert, after update) {
    CaseTriggerHandler.run(
        Trigger.operationType,
        Trigger.new,
        Trigger.oldMap
    );
}
