# Shared reading of a Thai bank statement table: a row with a date, a time and
# at least two amounts is a transaction, where the last amount is the running
# balance and the other is a debit or a credit depending on which column its
# right edge falls in.
#
# Subclasses describe one bank's formats: date pattern and year, the keywords
# that mark money in or out, and how a readable description is built.
class ThaiStatement::BankParser
  # Right-edge positions of the debit, credit and balance columns. When every
  # row's amount sits in the same place the two transaction columns coincide
  # (collapsed) and position cannot tell a debit from a credit.
  Layout = Data.define(:withdraw_x, :deposit_x, :balance_x) do
    def collapsed?
      withdraw_x == deposit_x
    end
  end

  AMOUNT_PATTERN = /\A\d{1,3}(?:,\d{3})*\.\d{2}\z/
  TIME_PATTERN = /\A\d{2}:\d{2}\z/

  # How far (in PDF units) an amount's right edge may sit from a column's edge.
  COLUMN_TOLERANCE = 12
  # Smallest gap between debit and credit right edges that counts as two columns.
  MIN_COLUMN_GAP = 8
  # A wrapped second line of a transaction sits closer than this to its first.
  CONTINUATION_MAX_Y_GAP = 25
  PLAUSIBLE_YEARS = 2000..2100
  BALANCE_TOLERANCE = BigDecimal("0.05")
  MAX_WARNINGS = 10
  MAX_DESCRIPTION_LENGTH = 200
  MAX_RAW_LINE_LENGTH = 300

  def self.parse(rows)
    new(rows).parse
  end

  def initialize(rows)
    @rows = rows
  end

  def parse
    warnings = []
    transactions = []

    merged = merge_continuation_rows(rows)
    layout = detect_layout(merged)
    unless layout
      return result([], [ ThaiStatement::ParseWarning.new(key: :no_layout, params: { bank: bank_name }) ])
    end

    previous_balance = opening_balance(merged)

    merged.each do |row|
      date_match = row_date_match(row)
      next unless date_match
      next unless row.any? { |item| time_item?(item) }

      amounts = row.select { |item| amount_item?(item) }
      next if amounts.size < 2

      type, amount, balance = resolve_amounts(row, amounts, layout, previous_balance)

      if previous_balance && balance
        expected = type == :income ? previous_balance + amount : previous_balance - amount
        if (expected - balance).abs > BALANCE_TOLERANCE
          warnings << ThaiStatement::ParseWarning.new(
            key: :balance_mismatch,
            params: { date: date_match[0], balance: format("%.2f", balance), expected: format("%.2f", expected) }
          )
        end
      end

      date = build_date(date_match)
      unless date
        warnings << ThaiStatement::ParseWarning.new(key: :invalid_date, params: { date: date_match[0] })
        next
      end

      text = row_text(row)
      keyword = classify_by_keyword(text)

      transactions << ThaiStatement::ParsedTransaction.new(
        date: date,
        amount: amount,
        type: type,
        description: clamp(build_description(text, keyword[:label]), MAX_DESCRIPTION_LENGTH),
        raw_line: clamp(text, MAX_RAW_LINE_LENGTH)
      )
      previous_balance = balance if balance
    end

    warnings.unshift(ThaiStatement::ParseWarning.new(key: :no_transactions, params: { bank: bank_name })) if transactions.empty?
    result(transactions, warnings)
  end

  private
    attr_reader :rows

    # --- Bank specifics, implemented by subclasses ---

    def bank
      raise NotImplementedError
    end

    def bank_name
      raise NotImplementedError
    end

    def date_pattern
      raise NotImplementedError
    end

    # Ordered [pattern, type, label] entries; the first match wins.
    def keyword_types
      raise NotImplementedError
    end

    def build_description(_text, label)
      label
    end

    # Calendar (CE) year for the statement's two-digit year.
    def calendar_year(_two_digit_year)
      raise NotImplementedError
    end

    # The balance carried forward from before the first row, when the statement states it.
    def opening_balance(_rows)
      nil
    end

    # --- Table reading ---

    def result(transactions, warnings)
      ThaiStatement::Result.new(bank: bank, transactions: transactions, warnings: warnings.first(MAX_WARNINGS))
    end

    def date_item?(item)
      item.str.strip.match?(date_pattern)
    end

    def time_item?(item)
      item.str.strip.match?(TIME_PATTERN)
    end

    def amount_item?(item)
      item.str.strip.match?(AMOUNT_PATTERN)
    end

    def row_date_match(row)
      item = row.find { |candidate| date_item?(candidate) }
      item&.str&.strip&.match(date_pattern)
    end

    def parse_amount(str)
      BigDecimal(str.strip.delete(","))
    end

    def right_edge(item)
      item.x + item.width
    end

    def row_text(row)
      row.map(&:str).join(" ").gsub(/[[:space:]]+/, " ").strip
    end

    def clamp(str, max)
      cleaned = str.gsub(/[[:space:]]+/, " ").strip
      cleaned.length > max ? "#{cleaned[0, max]}…" : cleaned
    end

    def build_date(match)
      year = calendar_year(match[3].to_i)
      return nil unless PLAUSIBLE_YEARS.cover?(year)

      Date.new(year, match[2].to_i, match[1].to_i)
    rescue Date::Error
      nil
    end

    # Some transactions wrap onto a second visual row for the type label and
    # amount (card payments, for one). Those rows carry no date of their own, so
    # they are folded back into the dated row above to keep their amount.
    def merge_continuation_rows(source_rows)
      merged = []

      source_rows.each do |row|
        if merged.empty? || row.any? { |item| date_item?(item) }
          merged << row.dup
          next
        end

        previous = merged.last
        y_gap = row.first && previous.first ? row.first.y - previous.first.y : 999

        if previous.any? { |item| date_item?(item) } && y_gap < CONTINUATION_MAX_Y_GAP
          previous.concat(row)
          previous.replace(previous.sort_by.with_index { |item, index| [ item.x, index ] })
        else
          merged << row.dup
        end
      end

      merged
    end

    # Amounts are right-aligned in their column, so right edges cluster tightly
    # while left edges vary with digit count. The balance is the rightmost
    # amount of every row; the other amount is a debit or a credit, which show
    # up as two clusters of right edges.
    def detect_layout(table_rows)
      balance_edges = []
      transaction_edges = []

      table_rows.each do |row|
        next unless row.any? { |item| date_item?(item) } && row.any? { |item| time_item?(item) }

        amounts = row.select { |item| amount_item?(item) }.sort_by.with_index { |item, index| [ item.x, index ] }
        next if amounts.size < 2

        balance_edges << right_edge(amounts.last)
        transaction_edges << right_edge(amounts.first)
      end

      return nil if balance_edges.empty? || transaction_edges.empty?

      balance_x = mean(balance_edges)
      clusters = cluster_xs(transaction_edges)

      if clusters
        Layout.new(withdraw_x: clusters[:left], deposit_x: clusters[:right], balance_x: balance_x)
      else
        centre = mean(transaction_edges)
        Layout.new(withdraw_x: centre, deposit_x: centre, balance_x: balance_x)
      end
    end

    # Splits X coordinates into two clusters at their largest gap, or returns
    # nil when the spread is too small to call two columns.
    def cluster_xs(xs)
      return nil if xs.size < 2

      sorted = xs.sort
      max_gap = 0
      gap_index = -1

      (1...sorted.size).each do |i|
        gap = sorted[i] - sorted[i - 1]
        if gap > max_gap
          max_gap = gap
          gap_index = i
        end
      end

      return nil if max_gap < MIN_COLUMN_GAP || gap_index.negative?

      { left: mean(sorted[0...gap_index]), right: mean(sorted[gap_index..]) }
    end

    def mean(values)
      values.sum / values.size.to_f
    end

    # The column whose edge is nearest, or nil when none is close enough. With a
    # collapsed layout the one transaction column is reported as :amount.
    def classify_by_x(x, layout)
      distances = {
        balance: (x - layout.balance_x).abs,
        deposit: (x - layout.deposit_x).abs,
        withdraw: (x - layout.withdraw_x).abs
      }
      nearest, distance = distances.min_by { |_column, d| d }
      return nil if distance > COLUMN_TOLERANCE

      layout.collapsed? && nearest != :balance ? :amount : nearest
    end

    def classify_by_keyword(text)
      keyword_types.each do |pattern, type, label|
        return { type: type, label: label } if text.match?(pattern)
      end

      { type: :expense, label: "รายการ" }
    end

    # Returns [type, amount, balance]. Column position decides; when it cannot
    # (two columns that both hold an amount, or an amount sitting between
    # columns) the description keyword and the amounts' sizes decide instead.
    def resolve_amounts(row, amounts, layout, previous_balance)
      withdraw = deposit = single = balance = nil

      amounts.each do |item|
        value = parse_amount(item.str)

        case classify_by_x(right_edge(item), layout)
        when :balance then balance = value
        when :deposit then deposit = value
        when :withdraw then withdraw = value
        when :amount then single = value
        end
      end

      keyword = classify_by_keyword(row_text(row))

      if single && deposit.nil? && withdraw.nil?
        # A statement with only debits (or only credits) has one amount column.
        # The change in balance says which, the keyword is the fallback.
        type = type_from_balance(single, balance, previous_balance) || keyword[:type]
        amount = single
      elsif deposit && withdraw.nil?
        type = :income
        amount = deposit
      elsif withdraw && deposit.nil?
        type = :expense
        amount = withdraw
      elsif deposit && withdraw
        type = keyword[:type]
        amount = type == :income ? deposit : withdraw
      else
        type = keyword[:type]
        sorted = amounts.map { |item| parse_amount(item.str) }.sort
        amount = sorted.first
        balance = sorted.last
      end

      balance ||= parse_amount(amounts.max_by(&:x).str)

      [ type, amount, balance ]
    end

    def type_from_balance(amount, balance, previous_balance)
      return nil unless amount && balance && previous_balance

      if (previous_balance + amount - balance).abs <= BALANCE_TOLERANCE
        :income
      elsif (previous_balance - amount - balance).abs <= BALANCE_TOLERANCE
        :expense
      end
    end
end
