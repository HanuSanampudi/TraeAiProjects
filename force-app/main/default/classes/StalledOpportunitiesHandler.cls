/**
 * Handler class for the StalledOpportunitiesAlert trigger.
 *
 * Identifies "stalled" opportunities — those that are open, have not changed
 * StageName, and have not been modified in the last 30 days.  When an Account
 * accumulates more than 10 such stalled opportunities, an email notification
 * is sent to the Account owner.
 */
public class StalledOpportunitiesHandler {

    @TestVisible
    private static final Integer STALLED_THRESHOLD = 10;

    @TestVisible
    private static final Integer STALE_DAYS = 30;

    /**
     * Main entry point called from the trigger.
     */
    public static void handleStalledOpportunities(
        List<Opportunity> newOpps,
        Map<Id, Opportunity> oldMap
    ) {
        Set<Id> accountIds = collectAffectedAccountIds(newOpps, oldMap);
        if (accountIds.isEmpty()) {
            return;
        }

        Map<Id, Integer> stalledCounts = countStalledOpportunitiesByAccount(accountIds);
        Set<Id> accountsOverThreshold = filterAccountsOverThreshold(stalledCounts);
        if (accountsOverThreshold.isEmpty()) {
            return;
        }

        sendAlertEmails(accountsOverThreshold, stalledCounts);
    }

    /**
     * Collect Account IDs from opportunities that could be stalled.
     * On insert: any opportunity with an AccountId.
     * On update: opportunities whose stage did NOT change (no progress).
     */
    @TestVisible
    private static Set<Id> collectAffectedAccountIds(
        List<Opportunity> newOpps,
        Map<Id, Opportunity> oldMap
    ) {
        Set<Id> accountIds = new Set<Id>();

        for (Opportunity opp : newOpps) {
            if (opp.AccountId == null) {
                continue;
            }

            if (oldMap == null) {
                // After insert — always evaluate the account
                accountIds.add(opp.AccountId);
            } else {
                Opportunity oldOpp = oldMap.get(opp.Id);
                // After update — only if stage has NOT moved forward
                if (opp.StageName == oldOpp.StageName) {
                    accountIds.add(opp.AccountId);
                }
            }
        }

        return accountIds;
    }

    /**
     * Query the number of stalled (open, unchanged, stale) opportunities
     * per Account.  A stalled opportunity is one that:
     *   - Is not Closed Won or Closed Lost
     *   - Has not been modified in the last STALE_DAYS days
     */
    @TestVisible
    private static Map<Id, Integer> countStalledOpportunitiesByAccount(Set<Id> accountIds) {
        Date cutoffDate = Date.today().addDays(-STALE_DAYS);

        List<AggregateResult> results = [
            SELECT AccountId, COUNT(Id) stalledCount
            FROM Opportunity
            WHERE AccountId IN :accountIds
              AND IsClosed = false
              AND LastModifiedDate < :cutoffDate
            GROUP BY AccountId
        ];

        Map<Id, Integer> stalledCounts = new Map<Id, Integer>();
        for (AggregateResult ar : results) {
            Id acctId = (Id) ar.get('AccountId');
            Integer cnt = (Integer) ar.get('stalledCount');
            stalledCounts.put(acctId, cnt);
        }

        return stalledCounts;
    }

    /**
     * Return only Accounts that exceed the stalled-opportunity threshold.
     */
    private static Set<Id> filterAccountsOverThreshold(Map<Id, Integer> stalledCounts) {
        Set<Id> overThreshold = new Set<Id>();
        for (Id acctId : stalledCounts.keySet()) {
            if (stalledCounts.get(acctId) > STALLED_THRESHOLD) {
                overThreshold.add(acctId);
            }
        }
        return overThreshold;
    }

    /**
     * Send an email to each Account owner whose account has exceeded the
     * stalled-opportunity threshold.
     */
    private static void sendAlertEmails(
        Set<Id> accountIds,
        Map<Id, Integer> stalledCounts
    ) {
        Map<Id, Account> accounts = new Map<Id, Account>([
            SELECT Id, Name, OwnerId, Owner.Email, Owner.Name
            FROM Account
            WHERE Id IN :accountIds
        ]);

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();

        for (Account acct : accounts.values()) {
            if (String.isBlank(acct.Owner.Email)) {
                continue;
            }

            Integer count = stalledCounts.get(acct.Id);

            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new List<String>{ acct.Owner.Email });
            mail.setSubject('Alert: ' + count + ' Stalled Opportunities on Account ' + acct.Name);
            mail.setPlainTextBody(buildEmailBody(acct, count));
            mail.setSaveAsActivity(false);
            emails.add(mail);
        }

        if (!emails.isEmpty()) {
            Messaging.sendEmail(emails);
        }
    }

    /**
     * Build a human-readable email body.
     */
    @TestVisible
    private static String buildEmailBody(Account acct, Integer stalledCount) {
        return 'Hi ' + acct.Owner.Name + ',\n\n'
            + 'Account "' + acct.Name + '" currently has ' + stalledCount
            + ' opportunities with no progress and no updates in the last '
            + STALE_DAYS + ' days.\n\n'
            + 'Please review these opportunities and take appropriate action '
            + 'to move them forward or close them.\n\n'
            + 'Stalled Opportunity Threshold: ' + STALLED_THRESHOLD + '\n'
            + 'Current Stalled Count: ' + stalledCount + '\n\n'
            + 'Thank you.';
    }
}
