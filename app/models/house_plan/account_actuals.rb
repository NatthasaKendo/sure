# Month-end cash of the plan's savings accounts, read from the accounts' daily
# balances. The current month reports the latest balance up to today. A month
# before every account's first balance is left out; an account with no balance
# yet that month counts as zero, and a balance that can't be converted to the
# plan currency is ignored for that month.
class HousePlan::AccountActuals
  # Only accounts the viewing user can see count: a plan is shared by the family,
  # but a member's private account must not leak into another member's totals.
  def initialize(plan, user:, today: Date.current)
    @plan = plan
    @user = user
    @today = today
  end

  # { first-of-month Date => BigDecimal }, oldest month first.
  def by_month
    @by_month ||= months.each_with_object({}) do |month, result|
      values = latest_by_account.filter_map { |_account_id, per_month| per_month[month] }
      result[month] = values.sum(0.to_d) if values.any?
    end
  end

  private
    attr_reader :plan, :user, :today

    def months
      first = plan.start_month
      last = today.beginning_of_month
      return [] if first > last

      (0..HousePlan::Month.between(first, last)).map { |offset| HousePlan::Month.add(first, offset) }
    end

    def account_ids
      @account_ids ||= user.accessible_accounts.where(id: plan.savings_account_ids).pluck(:id)
    end

    # { account_id => { month => balance in plan currency } }, with an account's
    # last known balance carried across months it has no row for.
    def latest_by_account
      @latest_by_account ||= begin
        rows = month_end_rows.group_by(&:account_id)

        rows.transform_values do |account_rows|
          by_month = account_rows.index_by { |row| row.date.beginning_of_month }
          carried = nil

          months.each_with_object({}) do |month, values|
            if (row = by_month[month])
              carried = converted(row)
            end
            values[month] = carried unless carried.nil?
          end
        end
      end
    end

    # The last balance on or before today in each calendar month, per account.
    def month_end_rows
      return [] if account_ids.empty?

      Balance.where(account_id: account_ids, date: plan.start_month..today)
             .select("DISTINCT ON (account_id, date_trunc('month', date)) account_id, date, currency, end_balance")
             .order(Arel.sql("account_id, date_trunc('month', date), date DESC"))
             .to_a
    end

    def converted(row)
      Money.new(row.end_balance, row.currency).exchange_to(plan.currency, date: row.date).amount
    rescue Money::ConversionError
      nil
    end
end
