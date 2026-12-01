class HousePlanItem < ApplicationRecord
  belongs_to :house_plan

  has_many :house_plan_item_categories, dependent: :destroy
  has_many :categories, through: :house_plan_item_categories

  enum :kind, { income: "income", expense: "expense", lump_sum: "lump_sum" }, validate: true

  attribute :start_month, HousePlan::MonthType.new
  attribute :end_month, HousePlan::MonthType.new

  # A lump sum lands in one month, so it has no end month.
  before_validation :clear_end_month, if: :lump_sum?

  validates :name, presence: true, length: { maximum: 255 }
  validates :kind, :start_month, presence: true
  validates :amount, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: HousePlan::MAX_AMOUNT }
  validate :end_month_not_before_start_month
  validate :categories_must_belong_to_family

  # Whether a recurring item runs in `month`.
  def active_in?(month)
    start_month <= month && (end_month.nil? || month <= end_month)
  end

  private
    def clear_end_month
      self.end_month = nil
    end

    def end_month_not_before_start_month
      return if end_month.nil? || start_month.nil? || end_month >= start_month

      errors.add(:end_month, :greater_than_or_equal_to, count: HousePlan::Month.label(start_month))
    end

    def categories_must_belong_to_family
      return if categories.all? { |category| category.family_id == house_plan&.family_id }

      errors.add(:categories, :invalid)
    end
end
