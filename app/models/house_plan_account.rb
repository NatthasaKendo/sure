class HousePlanAccount < ApplicationRecord
  belongs_to :house_plan
  belongs_to :account

  validates :account_id, uniqueness: { scope: :house_plan_id }
  validate :account_must_be_family_asset

  private
    def account_must_be_family_asset
      return if account.nil? || house_plan.nil?
      return if account.family_id == house_plan.family_id && account.classification == "asset"

      errors.add(:account, :invalid)
    end
end
