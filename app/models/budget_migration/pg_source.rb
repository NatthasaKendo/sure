require "pg"

# Reads the legacy "budget" app's Postgres database. The connection is opened
# read-only, and every method returns plain hashes keyed by column name, which
# is all BudgetMigration::Importer needs from a source, so a test can hand it a
# stub that answers the same methods.
class BudgetMigration::PgSource
  DEFAULTS = { host: "localhost", port: "5432", dbname: "budget", user: "budget", password: "budget" }.freeze

  def self.from_env(env = ENV)
    new(
      host: env.fetch("BUDGET_DB_HOST", DEFAULTS[:host]),
      port: env.fetch("BUDGET_DB_PORT", DEFAULTS[:port]),
      dbname: env.fetch("BUDGET_DB_NAME", DEFAULTS[:dbname]),
      user: env.fetch("BUDGET_DB_USER", DEFAULTS[:user]),
      password: env.fetch("BUDGET_DB_PASSWORD", DEFAULTS[:password])
    )
  end

  def initialize(host:, port:, dbname:, user:, password:)
    @connection_options = { host:, port: port.to_i, dbname:, user:, password: }
  end

  def accounts = rows("SELECT id, name, type, balance, color FROM accounts ORDER BY id")

  def categories = rows("SELECT id, name, type, icon, color FROM categories ORDER BY id")

  def transactions
    rows("SELECT id, account_id, category_id, amount, type, description, date, notes FROM transactions ORDER BY id")
  end

  def budgets = rows("SELECT id, category_id, month, limit_amount FROM budgets ORDER BY month, id")

  # The settings row holds one JSON document; {} when the plan was never used.
  def plan_settings
    row = rows("SELECT data FROM plan_settings WHERE id = 1", optional: true).first
    data = row && row["data"]
    data.is_a?(String) ? JSON.parse(data) : (data || {})
  end

  def plan_items
    rows("SELECT id, name, kind, amount, start_month, end_month, notes, category_ids FROM plan_items ORDER BY id", optional: true)
  end

  def plan_scenarios
    rows("SELECT id, name, purchase_month, house_price, down_payment, other_costs, annual_rate, years, extra_monthly " \
         "FROM plan_scenarios ORDER BY id", optional: true)
  end

  def plan_actuals = rows("SELECT month, balance, notes FROM plan_actuals ORDER BY month", optional: true)

  def plan_checklist = rows("SELECT id, text, done FROM plan_checklist ORDER BY id", optional: true)

  private
    attr_reader :connection_options

    # A table the old app never created (it adds the plan tables lazily) reads
    # as empty rather than failing the whole import.
    def rows(sql, optional: false)
      connection.exec(sql).to_a
    rescue PG::UndefinedTable
      raise unless optional

      []
    end

    def connection
      @connection ||= PG.connect(connection_options).tap do |conn|
        conn.type_map_for_results = PG::BasicTypeMapForResults.new(conn)
        conn.exec("SET default_transaction_read_only = on")
      end
    end
end
