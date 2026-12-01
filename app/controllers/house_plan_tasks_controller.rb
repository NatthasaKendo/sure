class HousePlanTasksController < ApplicationController
  include HousePlanScoped

  def create
    task = @house_plan.tasks.new(params.require(:house_plan_task).permit(:title))

    if task.save
      redirect_to_house_plan
    else
      redirect_to_house_plan(alert: task.errors.full_messages.to_sentence)
    end
  end

  def update
    @house_plan.tasks.find(params[:id]).update!(done: ActiveModel::Type::Boolean.new.cast(params.require(:house_plan_task)[:done]) || false)
    redirect_to_house_plan
  end

  def destroy
    @house_plan.tasks.find(params[:id]).destroy!
    redirect_to_house_plan
  end
end
