# One forum inside a class's forum area, backed by a Discourse subcategory.
class Portal::ClassForumCategory < ApplicationRecord
  self.table_name = :portal_class_forum_categories

  belongs_to :class_forum, class_name: 'Portal::ClassForum', inverse_of: :categories

  def closed?
    closed_at.present?
  end

  validates :name, presence: true, length: { maximum: 50 }
end
