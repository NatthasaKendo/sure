require "test_helper"

class HousePlan::MonthTest < ActiveSupport::TestCase
  test "parses a month input to the first of the month" do
    assert_equal Date.new(2026, 10, 1), HousePlan::Month.parse("2026-10")
  end

  test "parses dates and times to the first of their month" do
    assert_equal Date.new(2026, 10, 1), HousePlan::Month.parse(Date.new(2026, 10, 17))
    assert_equal Date.new(2026, 10, 1), HousePlan::Month.parse(Time.utc(2026, 10, 17, 8))
    assert_equal Date.new(2026, 10, 1), HousePlan::Month.parse("2026-10-17")
  end

  test "blank and invalid input is nil" do
    assert_nil HousePlan::Month.parse("")
    assert_nil HousePlan::Month.parse(nil)
    assert_nil HousePlan::Month.parse("2026-13")
    assert_nil HousePlan::Month.parse("not a month")
  end

  test "adds months across a year boundary" do
    assert_equal Date.new(2027, 2, 1), HousePlan::Month.add(Date.new(2026, 11, 1), 3)
    assert_equal Date.new(2026, 12, 1), HousePlan::Month.add(Date.new(2027, 1, 1), -1)
  end

  test "counts months between two months" do
    assert_equal 16, HousePlan::Month.between(Date.new(2026, 10, 1), Date.new(2028, 2, 1))
    assert_equal(-1, HousePlan::Month.between(Date.new(2026, 10, 1), Date.new(2026, 9, 1)))
  end

  test "labels a month with the Gregorian year in English" do
    assert_equal "Oct 2026", HousePlan::Month.label(Date.new(2026, 10, 1), locale: :en)
  end

  test "labels a month with the Buddhist year in Thai" do
    assert_equal "ต.ค. 2569", HousePlan::Month.label(Date.new(2026, 10, 1), locale: :th)
  end

  test "labels follow the active locale by default" do
    I18n.with_locale(:th) { assert_equal "ม.ค. 2570", HousePlan::Month.label(Date.new(2027, 1, 15)) }
  end

  test "the month type casts form input and keeps the first of the month" do
    type = HousePlan::MonthType.new

    assert_equal Date.new(2026, 10, 1), type.cast("2026-10")
    assert_equal Date.new(2026, 10, 1), type.cast(Date.new(2026, 10, 20))
    assert_nil type.cast("")
  end
end
