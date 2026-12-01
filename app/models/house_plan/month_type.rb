# Casts "YYYY-MM" strings, dates and times to the first day of the month, so a
# month column can be assigned straight from a month input.
class HousePlan::MonthType < ActiveRecord::Type::Date
  def cast(value)
    HousePlan::Month.parse(value) || (super&.beginning_of_month)
  end
end
