class Import::CleansController < ApplicationController
  include ViewableImports
  layout "imports"

  before_action :set_import

  def show
    unless @import.configured?
      redirect_path = if @import.is_a?(PdfImport)
        import_path(@import)
      elsif @import.is_a?(ThaiStatementImport)
        import_upload_path(@import)
      else
        import_configuration_path(@import)
      end
      return redirect_to redirect_path, alert: t(".not_configured")
    end

    rows = @import.rows_ordered

    if params[:view] == "errors"
      rows = rows.reject { |row| row.valid? }
    end

    @pagy, @rows = pagy_array(rows, limit: params[:per_page] || "10")
  end

  private
    def set_import
      @import = viewable_imports.find(params[:import_id])
    end
end
