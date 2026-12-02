# The class's Forum page: a teacher turns on the class's Discourse forum; adds, renames,
# reorders, closes, reopens and deletes the forums inside it (see ClassForumProvisioner);
# and copies links to the class's assignments to post in them.
class Portal::ClassForumsController < ApplicationController
  before_action :require_discourse
  before_action :load_clazz

  def show
    @class_forum = @portal_clazz.class_forum
    @offerings = @class_forum ? @portal_clazz.teacher_visible_offerings : []
  end

  def create
    ClassForumProvisioner.new(@portal_clazz).enable!
    redirect_to portal_clazz_forum_path(@portal_clazz), notice: 'The forum is on for this class.'
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  def add_forum
    category = ClassForumProvisioner.new(@portal_clazz).add_forum!(params[:name])
    if category.persisted?
      redirect_to portal_clazz_forum_path(@portal_clazz), notice: "Added the #{category.name} forum."
    else
      redirect_to portal_clazz_forum_path(@portal_clazz), alert: category.errors.full_messages.to_sentence
    end
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  def rename_forum
    category = ClassForumProvisioner.new(@portal_clazz).rename_forum!(find_category, params[:name])
    if category.errors.empty?
      redirect_to portal_clazz_forum_path(@portal_clazz), notice: "Renamed the forum to #{category.name}."
    else
      redirect_to portal_clazz_forum_path(@portal_clazz), alert: category.errors.full_messages.to_sentence
    end
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  def close_forum
    category = find_category
    ClassForumProvisioner.new(@portal_clazz).close_forum!(category)
    redirect_to portal_clazz_forum_path(@portal_clazz), notice: "Closed the #{category.name} forum."
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  def reopen_forum
    category = find_category
    ClassForumProvisioner.new(@portal_clazz).reopen_forum!(category)
    redirect_to portal_clazz_forum_path(@portal_clazz), notice: "Reopened the #{category.name} forum."
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  def move_forum
    ClassForumProvisioner.new(@portal_clazz).move_forum!(find_category, params[:direction] == 'up' ? -1 : 1)
    redirect_to portal_clazz_forum_path(@portal_clazz)
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  def delete_forum
    category = find_category
    if ClassForumProvisioner.new(@portal_clazz).delete_forum!(category)
      redirect_to portal_clazz_forum_path(@portal_clazz), notice: "Deleted the #{category.name} forum."
    else
      redirect_to portal_clazz_forum_path(@portal_clazz),
                  alert: "The #{category.name} forum has posts, so it can't be deleted. Close it instead to stop new posts."
    end
  rescue DiscourseAPI::Error => e
    discourse_failed(e)
  end

  private

  def find_category
    @portal_clazz.class_forum&.categories&.find(params[:category_id]) or raise ActiveRecord::RecordNotFound
  end

  def require_discourse
    head :not_found unless DiscourseAPI.configured?
  end

  def load_clazz
    @portal_clazz = Portal::Clazz.find(params[:clazz_id])
    authorize @portal_clazz, :forum?
  end

  def discourse_failed(error)
    Rails.logger.error("Class forum, class #{@portal_clazz.id}: #{error.message}")
    redirect_to portal_clazz_forum_path(@portal_clazz), alert: 'The forum could not be updated. Please try again.'
  end
end
