class HousePlanItemsController < ApplicationController
  include HousePlanScoped

  before_action :set_item, only: %i[edit update destroy]

  def new
    @item = @house_plan.items.new(kind: "expense", start_month: @house_plan.start_month)
  end

  def create
    @item = @house_plan.items.new
    assign_item

    if @item.save
      redirect_to_house_plan(notice: t(".success"))
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    assign_item

    if @item.save
      redirect_to_house_plan(notice: t(".success"))
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @item.destroy!
    redirect_to_house_plan(notice: t(".success"))
  end

  private
    def set_item
      @item = @house_plan.items.find(params[:id])
    end

    def assign_item
      @item.assign_attributes(item_params)
      @item.category_ids = @item.lump_sum? ? [] : family_category_ids
    end

    def item_params
      params.require(:house_plan_item).permit(:name, :kind, :amount, :start_month, :end_month, :notes)
    end

    # Category links only change when the form sent them, so "use actual" can
    # update the amount without touching them.
    def family_category_ids
      return @item.category_ids unless params[:house_plan_item]&.key?(:category_ids)

      Current.family.categories.where(id: Array(params[:house_plan_item][:category_ids]).compact_blank).pluck(:id)
    end
end
