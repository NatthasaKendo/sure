# Imports the legacy "budget" app (accounts, categories, transactions, monthly
# category limits and the house plan) into one Sure family.
#
# Safe to run again: each source row is remembered in BudgetImportMapping (and
# each transaction by its entry's source + external_id), so a second run only
# adds what is new and leaves what the user has since edited alone. With
# dry_run the whole import runs inside a transaction that is rolled back, so
# the summary shows exactly what would happen.
#
# Sure's sign convention: an entry amount is positive for money going out and
# negative for money coming in, so a budget expense becomes a positive entry
# and income a negative one. Account balances are reproduced through the
# opening balance: whatever the imported entries add up to, the opening anchor
# is set so the account ends on the balance the budget app showed.
class BudgetMigration::Importer
  CURRENCY = "THB"
  SOURCE = "budget_migration"

  ACCOUNT_TYPES = {
    "checking" => { accountable_type: "Depository", subtype: "checking" },
    "savings" => { accountable_type: "Depository", subtype: "savings" },
    "cash" => { accountable_type: "Depository", subtype: "cash" },
    "credit" => { accountable_type: "CreditCard" },
    "investment" => { accountable_type: "Investment" },
    "other" => { accountable_type: "OtherAsset" }
  }.freeze

  # The budget app used emoji for category icons; Sure uses Lucide icon names.
  EMOJI_ICONS = {
    "💼" => "briefcase", "💻" => "laptop", "📈" => "trending-up", "💰" => "coins", "🏠" => "house",
    "🍔" => "utensils", "🚗" => "car", "🎮" => "gamepad-2", "🏥" => "stethoscope", "🛍" => "shopping-bag",
    "💡" => "lightbulb", "🧾" => "receipt", "📚" => "book-open", "✈" => "plane", "📦" => "package"
  }.freeze

  # The plan settings the budget app stores. A key the source lacks is left at
  # the plan's own default (zero money, the current month, no fee measure),
  # never at a figure of ours, and the run says so.
  PLAN_SETTING_KEYS = %w[
    start_month starting_cash gross_income net_income comfort_pct bank_dsr_min_pct bank_dsr_max_pct
    emergency_months living_expense gov_measure_end horizon_months
  ].freeze

  LIABILITY_TYPES = %w[CreditCard].freeze

  SECTIONS = %i[categories accounts transactions budgets plan_settings plan_items plan_scenarios plan_actuals plan_tasks].freeze

  Summary = Struct.new(:counts, :warnings, :dry_run, keyword_init: true) do
    def record(section, outcome)
      counts[section][outcome] += 1
    end

    def warn(message)
      warnings << message
    end

    def to_s
      lines = [ dry_run ? "Budget migration DRY RUN (nothing was saved)" : "Budget migration finished" ]

      SECTIONS.each do |section|
        outcomes = counts[section].map { |outcome, number| "#{number} #{outcome.to_s.tr("_", " ")}" }
        lines << format("  %-15s %s", section.to_s.tr("_", " "), outcomes.presence&.join(", ") || "nothing to import")
      end

      lines << "Warnings (#{warnings.size}):" << warnings.map { |message| "  - #{message}" } if warnings.any?
      lines.flatten.join("\n")
    end
  end

  class FamilyNotFound < StandardError; end

  class << self
    # The family named by FAMILY_ID, or the family of the user with EMAIL.
    def family_from_env(env = ENV)
      if env["FAMILY_ID"].present?
        Family.find_by(id: env["FAMILY_ID"]) || raise(FamilyNotFound, "No family with id #{env["FAMILY_ID"]}")
      elsif env["EMAIL"].present?
        User.find_by(email: env["EMAIL"].strip.downcase)&.family || raise(FamilyNotFound, "No user with email #{env["EMAIL"]}")
      else
        raise FamilyNotFound, "Set FAMILY_ID or EMAIL to choose the family to import into"
      end
    end
  end

  attr_reader :summary

  def initialize(source:, family:, dry_run: false)
    @source = source
    @family = family
    @dry_run = dry_run
    @summary = Summary.new(counts: Hash.new { |hash, section| hash[section] = Hash.new(0) }, warnings: [], dry_run: dry_run)
    @accounts_to_sync = Set.new
    @accounts_by_source_id = {}
    @source_balances = {}
  end

  def call
    # A savepoint when already inside a transaction, so a dry run's rollback
    # still undoes the import.
    Family.transaction(requires_new: true) do
      import_categories
      import_accounts
      import_transactions
      settle_opening_balances
      import_budgets
      import_house_plan

      raise ActiveRecord::Rollback if dry_run?
    end

    sync_accounts_later unless dry_run?
    summary
  end

  private
    attr_reader :source, :family

    def dry_run?
      @dry_run
    end

    # ---- Mapping table -----------------------------------------------------

    def mapped(kind, source_id, model)
      mapping = BudgetImportMapping.find_by(family: family, source_kind: kind, source_id: source_id.to_s)
      mapping && model.find_by(id: mapping.target_id)
    end

    def remember(kind, source_id, record)
      mapping = BudgetImportMapping.find_or_initialize_by(family: family, source_kind: kind, source_id: source_id.to_s)
      mapping.update!(target_type: record.class.name, target_id: record.id)
    end

    # ---- Categories --------------------------------------------------------

    def import_categories
      source.categories.each do |row|
        if mapped("category", row["id"], family.categories)
          summary.record(:categories, :existing)
          next
        end

        # A category with the same name is the same category: names are unique
        # per family, and Sure's default categories overlap the budget's.
        category = family.categories.find_by(name: row["name"].to_s.strip)
        outcome = category ? :matched : :created
        category ||= family.categories.create!(
          name: row["name"].to_s.strip,
          color: category_color(row["color"]),
          lucide_icon: category_icon(row["icon"], row["name"])
        )

        remember("category", row["id"], category)
        summary.record(:categories, outcome)
      end
    end

    def category_color(color)
      color.to_s.match?(/\A#\h{6}\z/) ? color : Category::COLORS.first
    end

    def category_icon(emoji, name)
      key = emoji.to_s.delete("\uFE0F").strip
      EMOJI_ICONS[key] || Category.suggested_icon(name)
    end

    # ---- Accounts ----------------------------------------------------------

    def import_accounts
      source.accounts.each do |row|
        if (account = mapped("account", row["id"], family.accounts))
          accounts_by_source_id[row["id"].to_s] = account
          source_balances[account.id] = row["balance"].to_d
          summary.record(:accounts, :existing)
          next
        end

        type = ACCOUNT_TYPES[row["type"].to_s]
        unless type
          summary.warn("Account #{row["name"].inspect}: unknown type #{row["type"].inspect}, imported as other")
          type = ACCOUNT_TYPES.fetch("other")
        end

        account = family.accounts.create_and_sync(
          {
            name: row["name"],
            balance: target_balance(type, row["balance"]),
            currency: CURRENCY,
            accountable_type: type[:accountable_type],
            subtype: type[:subtype]
          }.compact,
          skip_initial_sync: true
        )

        remember("account", row["id"], account)
        accounts_by_source_id[row["id"].to_s] = account
        source_balances[account.id] = row["balance"].to_d
        @accounts_to_sync << account.id
        summary.record(:accounts, :created)
      end
    end

    # The budget app kept one signed balance per account (income adds, expenses
    # subtract). Sure stores a credit card as the amount owed, the other way up.
    def target_balance(type, balance)
      liability?(type) ? -balance.to_d : balance.to_d
    end

    def liability?(type)
      LIABILITY_TYPES.include?(type[:accountable_type])
    end

    # ---- Transactions ------------------------------------------------------

    def import_transactions
      source.transactions.each do |row|
        account = accounts_by_source_id[row["account_id"].to_s]
        unless account
          summary.record(:transactions, :skipped)
          summary.warn("Transaction #{row["id"]}: its account was not imported")
          next
        end

        # Transfers never moved a balance in the budget app and carry no
        # direction, so there is nothing faithful to import.
        next summary.record(:transactions, :skipped_transfer) if row["type"] == "transfer"

        external_id = "tx-#{row["id"]}"
        next summary.record(:transactions, :existing) if account.entries.exists?(source: SOURCE, external_id: external_id)

        entry = account.entries.new(
          date: parse_date(row["date"]),
          name: row["description"].presence || "(no description)",
          amount: entry_amount(row),
          currency: CURRENCY,
          notes: row["notes"].presence,
          source: SOURCE,
          external_id: external_id,
          entryable: Transaction.new(category: row["category_id"] && mapped("category", row["category_id"], family.categories))
        )

        if entry.save
          @accounts_to_sync << account.id
          summary.record(:transactions, :created)
        else
          summary.record(:transactions, :skipped)
          summary.warn("Transaction #{row["id"]} skipped: #{entry.errors.full_messages.to_sentence}")
        end
      end
    end

    # Expense -> positive (outflow), income -> negative (inflow).
    def entry_amount(row)
      amount = row["amount"].to_d
      row["type"] == "income" ? -amount : amount
    end

    def parse_date(value)
      Date.iso8601(value.to_s[0, 10])
    rescue Date::Error
      nil
    end

    # With the entries in place, sets the opening anchor of every account the
    # run created or added entries to, so it ends on the balance the budget app
    # showed. Entries added by earlier runs count too, which keeps a re-run
    # consistent; an account the run did not touch is left as the user has it.
    def settle_opening_balances
      accounts_by_source_id.each_value.uniq(&:id).each do |account|
        target = target_for(account)
        next if target.nil? || !@accounts_to_sync.include?(account.id)

        imported = account.entries.where(source: SOURCE)
        flow = imported.sum(:amount)
        opening = liability_account?(account) ? target - flow : target + flow
        oldest = imported.minimum(:date)
        manager = Account::OpeningBalanceManager.new(account)
        date = [ oldest && oldest - 1.day, manager.opening_date ].compact.min
        date = [ date, Entry.min_supported_date + 1.day ].max

        result = manager.set_opening_balance(balance: opening, date: date)
        summary.warn("Account #{account.name.inspect}: #{result.error}") if result.error
      end
    end

    def target_for(account)
      balance = source_balances[account.id]
      return if balance.nil?

      liability_account?(account) ? -balance : balance
    end

    def liability_account?(account)
      LIABILITY_TYPES.include?(account.accountable_type)
    end

    # ---- Budgets -----------------------------------------------------------

    def import_budgets
      limits = source.budgets.group_by { |row| row["month"].to_s }

      limits.each do |month, rows|
        start_date = HousePlan::Month.parse(month)
        budget = start_date && Budget.find_or_bootstrap(family, start_date: start_date, household: true)

        unless budget
          rows.each { summary.record(:budgets, :skipped) }
          summary.warn("Budget #{month}: #{budget_skip_reason(start_date)}, skipped #{rows.size} limit(s)")
          next
        end

        rows.each { |row| import_budget_limit(budget, row) }

        allocated = budget.budget_categories.sum(:budgeted_spending)
        budget.update!(budgeted_spending: [ budget.budgeted_spending.to_d, allocated ].max)
      end
    end

    # Sure budgets the household budget only while the family keeps it; the
    # other reason a month comes back empty is a date Sure will not budget.
    def budget_skip_reason(start_date)
      if start_date && family.personal_budgets? && !family.household_budget_enabled?
        "the family has turned its household budget off, and limits are imported into the household budget"
      else
        "outside the months Sure can budget"
      end
    end

    # Only fills a limit that is still zero, so a figure the user has set in
    # Sure since the first run is never overwritten.
    def import_budget_limit(budget, row)
      category = mapped("category", row["category_id"], family.categories)
      budget_category = category && budget.budget_categories.find_by(category: category)
      return summary.record(:budgets, :skipped) unless budget_category

      if budget_category.budgeted_spending.to_d.zero?
        budget_category.update!(budgeted_spending: row["limit_amount"].to_d)
        summary.record(:budgets, :created)
      else
        summary.record(:budgets, :existing)
      end
    end

    # ---- House plan --------------------------------------------------------

    def import_house_plan
      plan = HousePlan.for(family)
      import_plan_settings(plan)
      import_plan_items(plan)
      import_plan_scenarios(plan)
      import_plan_actuals(plan)
      import_plan_tasks(plan)
    end

    # The settings are one row, applied the first time only: after that the
    # plan belongs to the user.
    def import_plan_settings(plan)
      return summary.record(:plan_settings, :existing) if mapped("plan_settings", 1, HousePlan)

      data = source.plan_settings.to_h.stringify_keys
      (PLAN_SETTING_KEYS - data.keys).each do |key|
        summary.warn("House plan setting #{key} is missing in the source, left at the Sure default")
      end
      account_ids = Array(data["savings_account_ids"]).filter_map do |id|
        account = accounts_by_source_id[id.to_s]

        if account.nil? || liability_account?(account)
          summary.warn("House plan savings account #{id} is not an imported asset account, left out")
          next
        end

        account.id
      end

      plan.assign_attributes(data.slice(*PLAN_SETTING_KEYS).compact.merge(currency: CURRENCY))
      plan.savings_account_ids = account_ids
      plan.save!

      remember("plan_settings", 1, plan)
      summary.record(:plan_settings, :created)
    end

    def import_plan_items(plan)
      source.plan_items.each do |row|
        next summary.record(:plan_items, :existing) if mapped("plan_item", row["id"], HousePlanItem)

        item = plan.items.new(
          name: row["name"], kind: row["kind"], amount: row["amount"].to_d,
          start_month: row["start_month"], end_month: row["end_month"], notes: row["notes"]
        )
        item.category_ids = Array(row["category_ids"]).filter_map { |id| mapped("category", id, family.categories)&.id }
        item.save!

        remember("plan_item", row["id"], item)
        summary.record(:plan_items, :created)
      end
    end

    def import_plan_scenarios(plan)
      source.plan_scenarios.each do |row|
        next summary.record(:plan_scenarios, :existing) if mapped("plan_scenario", row["id"], HousePlanScenario)

        scenario = plan.scenarios.create!(
          name: row["name"], purchase_month: row["purchase_month"], house_price: row["house_price"].to_d,
          down_payment: row["down_payment"].to_d, other_costs: row["other_costs"].to_d,
          annual_rate: row["annual_rate"].to_d, years: row["years"], extra_monthly: row["extra_monthly"].to_d
        )

        remember("plan_scenario", row["id"], scenario)
        summary.record(:plan_scenarios, :created)
      end
    end

    # A month is its own key, so an existing actual is simply left alone.
    def import_plan_actuals(plan)
      source.plan_actuals.each do |row|
        month = HousePlan::Month.parse(row["month"])
        next summary.record(:plan_actuals, :skipped) unless month
        next summary.record(:plan_actuals, :existing) if plan.actuals.exists?(month: month)

        plan.actuals.create!(month: month, balance: row["balance"].to_d, notes: row["notes"])
        summary.record(:plan_actuals, :created)
      end
    end

    def import_plan_tasks(plan)
      source.plan_checklist.each do |row|
        next summary.record(:plan_tasks, :existing) if mapped("plan_task", row["id"], HousePlanTask)

        task = plan.tasks.create!(title: row["text"], done: row["done"] == true)
        remember("plan_task", row["id"], task)
        summary.record(:plan_tasks, :created)
      end
    end

    # ---- Syncing -----------------------------------------------------------

    # Entries and anchors were written directly, so balances and history are
    # rebuilt the way Sure does after any account change: a sync per account.
    def sync_accounts_later
      family.accounts.where(id: @accounts_to_sync.to_a).find_each(&:sync_later)
    end

    attr_reader :accounts_by_source_id, :source_balances
end
