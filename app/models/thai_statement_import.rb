# A Kasikorn or Krungthai statement PDF, read into the same rows a CSV import
# works from. Uploading the PDF parses it straight into rows (and keeps the
# result as a normalized CSV), so the review, category mapping, duplicate
# matching and publish steps are the ones TransactionImport already has.
class ThaiStatementImport < TransactionImport
  CURRENCY = "THB"

  # Describes the normalized CSV written by #import_statement!: inflows are
  # positive, dates ISO, one fixed column set.
  CSV_HEADERS = %w[date amount name category].freeze
  STATEMENT_SETTINGS = {
    col_sep: ",",
    amount_type_strategy: "signed_amount",
    signage_convention: "inflows_positive",
    date_format: "%Y-%m-%d",
    number_format: "1,234.56",
    rows_to_skip: 0,
    date_col_label: "date",
    amount_col_label: "amount",
    name_col_label: "name",
    category_col_label: "category"
  }.freeze

  # Parses +pdf_content+ and replaces this import's rows with its transactions,
  # all targeting +account+. Raises a ThaiStatement::Error when nothing can be
  # imported; the import is left as it was. Returns the parse result.
  def import_statement!(pdf_content, account:)
    raise ThaiStatement::CurrencyMismatchError unless account.currency == CURRENCY

    result = ThaiStatement.parse(pdf_content)
    raise ThaiStatement::UnsupportedBankError if result.bank == :unknown
    raise ThaiStatement::NoTransactionsError if result.transactions.empty?

    transaction do
      update!(
        STATEMENT_SETTINGS.merge(
          account: account,
          raw_file_str: normalized_csv(result.transactions),
          column_mappings: (column_mappings || {}).merge("thai_statement" => statement_metadata(result))
        )
      )
      generate_rows_from_csv
      reload.sync_mappings
    end

    result
  end

  # Bank and parser warnings from the last upload, for the review step.
  def statement_bank
    column_mappings&.dig("thai_statement", "bank")
  end

  def statement_warnings
    Array(column_mappings&.dig("thai_statement", "warnings"))
  end

  def column_keys
    %i[date amount name category]
  end

  # Suggested categories are existing ones, so there is only something to map
  # when rows carry a category; tags and accounts never come from a statement.
  def mapping_steps
    rows.where.not(category: [ nil, "" ]).exists? ? [ Import::CategoryMapping ] : []
  end

  def csv_template
    nil
  end

  private
    def normalized_csv(transactions)
      categorizer = ThaiStatement::Categorizer.new(family)

      CSV.generate do |csv|
        csv << CSV_HEADERS

        transactions.each do |parsed|
          signed = parsed.type == :income ? parsed.amount : -parsed.amount
          csv << [
            parsed.date.iso8601,
            format("%.2f", signed),
            parsed.description,
            categorizer.suggest(parsed.description, parsed.type)
          ]
        end
      end
    end

    def statement_metadata(result)
      { "bank" => result.bank.to_s, "warnings" => result.warnings.map(&:message) }
    end
end
