# Builds the positioned text rows the bank parsers read, so parsers can be
# tested without a PDF. Columns are given by the right edge of their amounts,
# as in a real statement where numbers are right-aligned.
module ThaiStatementTestHelper
  CHAR_WIDTH = 5.0

  WITHDRAW_RIGHT = 380.0
  DEPOSIT_RIGHT = 450.0
  BALANCE_RIGHT = 520.0

  def text_item(str, x, y)
    ThaiStatement::PdfExtractor::Item.new(str: str, x: x.to_f, y: y.to_f, width: str.length * CHAR_WIDTH, page: 1)
  end

  def amount_item(str, right_edge, y)
    width = str.length * CHAR_WIDTH
    ThaiStatement::PdfExtractor::Item.new(str: str, x: right_edge - width, y: y.to_f, width: width, page: 1)
  end

  # A transaction line: date, time and label on the left, one debit or credit
  # amount and the balance in their columns, details after the table.
  def statement_row(y, date:, time: "10:15", label: "", withdraw: nil, deposit: nil, balance: nil, details: nil)
    [
      text_item(date, 20, y),
      text_item(time, 100, y),
      (text_item(label, 150, y) if label.present?),
      (amount_item(withdraw, WITHDRAW_RIGHT, y) if withdraw),
      (amount_item(deposit, DEPOSIT_RIGHT, y) if deposit),
      (amount_item(balance, BALANCE_RIGHT, y) if balance),
      (text_item(details, 560, y) if details.present?)
    ].compact
  end

  # A line with no date, as a wrapped continuation or a header row.
  def plain_row(y, *cells)
    cells.map { |str, x| text_item(str, x, y) }
  end
end
