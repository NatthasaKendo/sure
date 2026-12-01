class HousePlanTask < ApplicationRecord
  belongs_to :house_plan

  validates :title, presence: true, length: { maximum: 255 }
end
