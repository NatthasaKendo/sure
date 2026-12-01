class HousePlanActual < ApplicationRecord
  belongs_to :house_plan

  attribute :month, HousePlan::MonthType.new

  validates :month, presence: true, uniqueness: { scope: :house_plan_id }
  validates :balance, numericality: { greater_than_or_equal_to: -HousePlan::MAX_AMOUNT, less_than_or_equal_to: HousePlan::MAX_AMOUNT }
end
