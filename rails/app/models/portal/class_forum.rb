# A class's area in the Discourse forum (see ClassForumProvisioner).
class Portal::ClassForum < ApplicationRecord
  self.table_name = :portal_class_forums

  belongs_to :clazz, class_name: 'Portal::Clazz'
  has_many :categories, -> { order(:position, :id) }, class_name: 'Portal::ClassForumCategory',
           foreign_key: :class_forum_id, dependent: :destroy, inverse_of: :class_forum

  validates :clazz_id, uniqueness: true
end
