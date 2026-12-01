require "test_helper"

class HousePlan::ProjectionTest < ActiveSupport::TestCase
  Plan = Struct.new(:start_month, :starting_cash, :horizon_months, keyword_init: true)
  Item = Struct.new(:kind, :amount, :start_month, :end_month, keyword_init: true)

  def month(year, month)
    Date.new(year, month, 1)
  end

  def projection(items, starting_cash: 100_000, horizon_months: 6)
    HousePlan::Projection.new(Plan.new(start_month: month(2026, 10), starting_cash: starting_cash, horizon_months: horizon_months), items)
  end

  test "accumulates monthly savings from the starting cash" do
    rows = projection([
      Item.new(kind: "income", amount: 43_000, start_month: month(2026, 10), end_month: nil),
      Item.new(kind: "expense", amount: 13_000, start_month: month(2026, 10), end_month: nil)
    ]).rows

    assert_equal 6, rows.size
    assert_equal month(2026, 10), rows.first.month
    assert_equal month(2027, 3), rows.last.month
    assert_equal 30_000, rows.first.monthly_savings
    assert_equal 130_000, rows.first.balance
    assert_equal 280_000, rows.last.balance
  end

  test "an item stops after its end month" do
    rows = projection([
      Item.new(kind: "income", amount: 40_000, start_month: month(2026, 10), end_month: nil),
      Item.new(kind: "expense", amount: 12_500, start_month: month(2026, 10), end_month: month(2026, 12))
    ]).rows

    assert_equal [ 27_500, 27_500, 27_500, 40_000, 40_000, 40_000 ], rows.map(&:monthly_savings)
  end

  test "an item does not apply before its start month" do
    rows = projection([ Item.new(kind: "income", amount: 1_000, start_month: month(2027, 1), end_month: nil) ]).rows

    assert_equal [ 0, 0, 0, 1_000, 1_000, 1_000 ], rows.map(&:income)
  end

  test "a lump sum lands once in its month" do
    rows = projection([ Item.new(kind: "lump_sum", amount: 240_000, start_month: month(2026, 12), end_month: nil) ]).rows

    assert_equal [ 0, 0, 240_000, 0, 0, 0 ], rows.map(&:lump_sum)
    assert_equal [ 100_000, 100_000, 340_000, 340_000, 340_000, 340_000 ], rows.map(&:balance)
    assert_equal 0, rows[2].monthly_savings
  end

  test "row_for finds a month and is nil outside the horizon" do
    projection = projection([])

    assert_equal month(2026, 12), projection.row_for(month(2026, 12)).month
    assert_nil projection.row_for(month(2030, 1))
  end

  test "groups months with the same saving into phases and splits at lump sums" do
    phases = projection([
      Item.new(kind: "income", amount: 40_000, start_month: month(2026, 10), end_month: nil),
      Item.new(kind: "expense", amount: 10_000, start_month: month(2026, 10), end_month: month(2026, 11)),
      Item.new(kind: "lump_sum", amount: 50_000, start_month: month(2027, 2), end_month: nil)
    ]).phases

    # March saves the same as February, so it joins February's phase; the lump
    # sum is what starts that phase.
    assert_equal [ [ month(2026, 10), month(2026, 11), 30_000 ], [ month(2026, 12), month(2027, 1), 40_000 ],
                   [ month(2027, 2), month(2027, 3), 40_000 ] ],
                 phases.map { |phase| [ phase.start_month, phase.end_month, phase.monthly_savings ] }
    assert_equal [ { month: month(2027, 2), amount: 50_000 } ], phases[2].lump_sums
    assert_equal 100_000 + 60_000 + 80_000, phases[1].end_balance
    assert_equal 240_000 + 40_000 + 50_000 + 40_000, phases[2].end_balance
  end
end
