/**
 * Trigger: StalledOpportunitiesAlert
 *
 * Fires after Opportunity insert or update. When an Opportunity has had no
 * progress (Stage unchanged) and no recent modification, it checks whether
 * the parent Account now has more than 10 such stalled opportunities.
 * If so, an email alert is sent to the Account owner.
 */
trigger StalledOpportunitiesAlert on Opportunity (after insert, after update) {
    StalledOpportunitiesHandler.handleStalledOpportunities(Trigger.new, Trigger.oldMap);
}
