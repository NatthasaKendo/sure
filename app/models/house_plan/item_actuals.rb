# What really happened against each plan item: the average monthly total of its
# linked categories over the last three full months, and this month so far.
#
# Only months with any activity at all count toward the average, so a newly
# started log isn't averaged against empty months. Expense items sum the net
# spending of their categories; income items the net income (inflows are
# negative entry amounts in Sure). Transfers and other budget-excluded kinds
# stay out, and amounts in other currencies are converted at the month's end.
class HousePlan::ItemActuals
  WINDOW_MONTHS = 3

  Actual = Struct.new(:item, :average, :months, :this_month, keyword_init: true)

  # Reads only the entries of accounts the viewing user can see and that count
  # in reports, as the budget does.
  def initialize(plan, user:, today: Date.current)
    @plan = plan
    @user = user
    @today = today
  end

  # { item id => Actual } for the items that have linked categories.
  def by_item
    @by_item ||= linked_items.index_by(&:id).transform_values { |item| actual_for(item) }
  end

  def for(item)
    by_item[item.id]
  end

  # How much worse than plan the real monthly figure is (positive = behind
  # plan), or nil when there is nothing to compare.
  def shortfall(item)
    average = self.for(item)&.average
    return if average.nil?

    item.expense? ? average - item.amount : item.amount - average
  end

  # Shortfall summed over the items running this month: only those affect what
  # is being saved now.
  def total_shortfall
    plan.items.select { |item| item.active_in?(current_month) }
              .sum(0.to_d) { |item| [ shortfall(item) || 0, 0 ].max }
  end

  private
    attr_reader :plan, :user, :today

    def current_month
      today.beginning_of_month
    end

    def window
      @window ||= (1..WINDOW_MONTHS).map { |back| HousePlan::Month.add(current_month, -back) }.reverse
    end

    def linked_items
      @linked_items ||= plan.items.includes(:house_plan_item_categories).reject do |item|
        item.lump_sum? || item.house_plan_item_categories.empty?
      end
    end

    def actual_for(item)
      category_ids = item.house_plan_item_categories.map(&:category_id)
      total_for = ->(month) { total(item.kind, category_ids, month) }
      months = window.select { |month| active_months.include?(month) }
                     .map { |month| { month: month, total: total_for.(month) } }

      Actual.new(
        item: item,
        average: months.any? ? months.sum(0.to_d) { |m| m[:total] } / months.size : nil,
        months: months,
        this_month: total_for.(current_month)
      )
    end

    def total(kind, category_ids, month)
      sums = monthly_sums[month] || {}
      raw = category_ids.sum(0.to_d) { |id| sums[id] || 0 }
      kind == "income" ? -raw : raw
    end

    def active_months
      @active_months ||= entries.where(entryable_type: "Transaction", date: window.first..current_month.end_of_month)
                                .distinct.pluck(Arel.sql("date_trunc('month', entries.date)::date")).to_set
    end

    # { month => { category id => net entry amount in plan currency } }
    def monthly_sums
      @monthly_sums ||= begin
        range = window.first..current_month.end_of_month

        entries.joins("INNER JOIN transactions ON transactions.id = entries.entryable_id")
               .where(entries: { entryable_type: "Transaction", date: range })
               .where.not(transactions: { category_id: nil })
               .where.not(transactions: { kind: Transaction::BUDGET_EXCLUDED_KINDS })
               .group(Arel.sql("date_trunc('month', entries.date)::date"), "transactions.category_id", "entries.currency")
               .sum("entries.amount")
               .each_with_object(Hash.new { |hash, month| hash[month] = Hash.new(0.to_d) }) do |((month, category_id, currency), amount), sums|
                 converted = convert(amount, currency, month)
                 sums[month][category_id] += converted if converted
               end
      end
    end

    def entries
      Entry.where(account_id: plan.family.accounts.accessible_by(user).included_in_reports.select(:id)).where(excluded: false)
    end

    def convert(amount, currency, month)
      Money.new(amount, currency).exchange_to(plan.currency, date: month.end_of_month).amount
    rescue Money::ConversionError
      nil
    end
end
