module HousePlansHelper
  SCENARIO_COLORS = Category::COLORS.first(5).freeze

  STATUS_TONES = { ok: :success, tight: :warning, short: :error }.freeze
  KIND_TONES = { "income" => :success, "expense" => :error, "lump_sum" => :info }.freeze

  def plan_month_label(month)
    HousePlan::Month.label(month)
  end

  def plan_money(plan, amount, precision: 0)
    plan.money(amount).format(precision: precision)
  end

  # "+฿1,000" / "-฿1,000" for a difference against the plan.
  def plan_signed_money(plan, amount)
    sign = amount.positive? ? "+" : (amount.negative? ? "-" : "")
    "#{sign}#{plan_money(plan, amount.abs)}"
  end

  def plan_scenario_color(index)
    SCENARIO_COLORS[index % SCENARIO_COLORS.size]
  end

  def plan_month_range_label(start_month, end_month)
    return plan_month_label(start_month) if start_month == end_month

    "#{plan_month_label(start_month)} – #{plan_month_label(end_month)}"
  end

  # The projected cash balance as a chart series labelled in the active locale
  # (Buddhist year in Thai). Nil when there are too few months to draw.
  def plan_projection_series(plan, projection)
    return if projection.rows.size < 2

    previous = nil
    values = projection.rows.map do |row|
      value = plan.money(row.balance)
      point = Series::Value.new(
        date: row.month,
        date_formatted: plan_month_label(row.month),
        value: value,
        trend: Trend.new(current: value, previous: previous)
      )
      previous = value
      point
    end

    Series.new(start_date: values.first.date, end_date: values.last.date, interval: "1 month", values: values)
  end
end
