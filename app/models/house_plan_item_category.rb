class HousePlanItemCategory < ApplicationRecord
  belongs_to :house_plan_item
  belongs_to :category

  validates :category_id, uniqueness: { scope: :house_plan_item_id }
end
