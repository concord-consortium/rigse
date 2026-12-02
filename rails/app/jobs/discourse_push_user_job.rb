# Applies a user's current classes to their Discourse groups (see DiscourseAPI#push_user).
class DiscoursePushUserJob < ApplicationJob
  queue_as :default

  # Queues a push when a change to this class's membership matters to Discourse.
  def self.enqueue_for(clazz, user)
    return unless user && clazz&.class_forum && DiscourseAPI.configured?
    perform_later(user.id)
  end

  def perform(user_id)
    user = User.find_by(id: user_id)
    DiscourseAPI.new.push_user(user) if user && DiscourseAPI.configured?
  end
end
