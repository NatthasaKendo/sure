# Month-by-month cash projection from the plan's start month for its horizon.
# Takes any plan-like object (start_month, starting_cash, horizon_months) and
# items (kind, amount, start_month, end_month), so the maths runs without the
# database.
class HousePlan::Projection
  Row = Data.define(:month, :income, :expense, :lump_sum, :monthly_savings, :balance)

  # A run of consecutive months with the same monthly savings and no lump sum,
  # for the timeline.
  Phase = Struct.new(:start_month, :end_month, :monthly_savings, :lump_sums, :end_balance, keyword_init: true)

  def initialize(plan, items)
    @plan = plan
    @items = items.to_a
  end

  def rows
    @rows ||= begin
      balance = plan.starting_cash.to_d

      Array.new(plan.horizon_months) do |index|
        month = HousePlan::Month.add(plan.start_month, index)
        income = recurring_total("income", month)
        expense = recurring_total("expense", month)
        lump_sum = lump_sum_total(month)
        monthly_savings = income - expense
        balance += monthly_savings + lump_sum

        Row.new(month:, income:, expense:, lump_sum:, monthly_savings:, balance:)
      end
    end
  end

  def row_for(month)
    rows_by_month[month]
  end

  def phases
    rows.each_with_object([]) do |row, phases|
      last = phases.last

      if last && last.monthly_savings == row.monthly_savings && row.lump_sum.zero?
        last.end_month = row.month
        last.end_balance = row.balance
      else
        lump_sums = row.lump_sum.zero? ? [] : [ { month: row.month, amount: row.lump_sum } ]
        phases << Phase.new(start_month: row.month, end_month: row.month, monthly_savings: row.monthly_savings,
                            lump_sums:, end_balance: row.balance)
      end
    end
  end

  private
    attr_reader :plan, :items

    def rows_by_month
      @rows_by_month ||= rows.index_by(&:month)
    end

    def recurring_total(kind, month)
      items.sum(0.to_d) { |item| item.kind == kind && active?(item, month) ? item.amount.to_d : 0 }
    end

    def lump_sum_total(month)
      items.sum(0.to_d) { |item| item.kind == "lump_sum" && item.start_month == month ? item.amount.to_d : 0 }
    end

    def active?(item, month)
      item.start_month <= month && (item.end_month.nil? || month <= item.end_month)
    end
end
