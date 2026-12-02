# Applies every member's current classes to their Discourse groups.
class DiscourseSyncClassJob < ApplicationJob
  queue_as :default

  def perform(clazz_id)
    clazz = Portal::Clazz.find_by(id: clazz_id)
    ClassForumProvisioner.new(clazz).sync_members if clazz&.class_forum && DiscourseAPI.configured?
  end
end
