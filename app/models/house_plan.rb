# A family's house-buying savings plan: cash-flow items projected month by month,
# purchase scenarios checked against that projection, and the savings accounts
# whose real balances are compared with it.
class HousePlan < ApplicationRecord
  MAX_HORIZON_MONTHS = 600
  # Well below the decimal(19,4) columns, so an oversized figure fails validation
  # instead of raising a database error.
  MAX_AMOUNT = 10**12

  belongs_to :family

  has_many :house_plan_accounts, dependent: :destroy
  has_many :savings_accounts, through: :house_plan_accounts, source: :account
  has_many :items, -> { order(:kind, :start_month, :created_at) }, class_name: "HousePlanItem", dependent: :destroy
  has_many :scenarios, -> { order(:purchase_month, :created_at) }, class_name: "HousePlanScenario", dependent: :destroy
  has_many :actuals, -> { order(:month) }, class_name: "HousePlanActual", dependent: :destroy
  has_many :tasks, -> { order(:created_at) }, class_name: "HousePlanTask", dependent: :destroy

  attribute :start_month, HousePlan::MonthType.new
  attribute :gov_measure_end, HousePlan::MonthType.new

  validates :currency, :start_month, presence: true
  validates :starting_cash, :gross_income, :net_income, :living_expense,
            numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: MAX_AMOUNT }
  validates :comfort_pct, :bank_dsr_min_pct, :bank_dsr_max_pct,
            numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validates :emergency_months, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 120 }
  validates :horizon_months, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_HORIZON_MONTHS }
  validate :savings_accounts_must_belong_to_family

  class << self
    # The family's plan, created with neutral defaults on first visit.
    def for(family)
      family.house_plan || family.create_house_plan!(currency: family.primary_currency_code, start_month: Date.current)
    rescue ActiveRecord::RecordNotUnique
      family.reload_house_plan
    end
  end

  def projection
    @projection ||= HousePlan::Projection.new(self, items)
  end

  def evaluate(scenario)
    HousePlan::ScenarioEvaluation.new(scenario: scenario, plan: self, projection: projection)
  end

  def affordability(annual_rate:, years:, price: 0, down_payment: 0)
    HousePlan::Affordability.new(self, annual_rate:, years:, price:, down_payment:)
  end

  # Payment the household can carry comfortably, as a share of net income.
  def comfort_payment
    net_income * comfort_pct / 100
  end

  # Payments a bank would allow at its minimum and maximum debt-service ratio,
  # which is charged against gross income.
  def bank_min_payment
    gross_income * bank_dsr_min_pct / 100
  end

  def bank_max_payment
    gross_income * bank_dsr_max_pct / 100
  end

  def account_actuals(user)
    (@account_actuals ||= {})[user.id] ||= HousePlan::AccountActuals.new(self, user: user)
  end

  def item_actuals(user)
    (@item_actuals ||= {})[user.id] ||= HousePlan::ItemActuals.new(self, user: user)
  end

  # Month-end cash by month: a hand-entered balance overrides the one read from
  # the linked accounts.
  def actual_balances(user)
    account_actuals(user).by_month.merge(actuals.to_h { |actual| [ actual.month, actual.balance ] })
  end

  def money(amount)
    Money.new(amount, currency)
  end

  private
    def savings_accounts_must_belong_to_family
      return if savings_accounts.all? { |account| account.family_id == family_id }

      errors.add(:savings_accounts, :invalid)
    end
end
