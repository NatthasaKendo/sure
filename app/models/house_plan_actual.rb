class HousePlanActual < ApplicationRecord
  belongs_to :house_plan

  attribute :month, HousePlan::MonthType.new

  validates :month, presence: true, uniqueness: { scope: :house_plan_id }
  validates :balance, numericality: true
end
