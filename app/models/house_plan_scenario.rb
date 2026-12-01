class HousePlanScenario < ApplicationRecord
  belongs_to :house_plan

  attribute :purchase_month, HousePlan::MonthType.new

  validates :name, presence: true, length: { maximum: 255 }
  validates :purchase_month, presence: true
  validates :house_price, numericality: { greater_than: 0, less_than_or_equal_to: HousePlan::MAX_AMOUNT }
  validates :down_payment, :other_costs, :extra_monthly, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: HousePlan::MAX_AMOUNT }
  validates :annual_rate, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :years, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 50 }
end
