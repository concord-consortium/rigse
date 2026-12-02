class CreatePortalClassForums < ActiveRecord::Migration[8.0]
  def change
    # A class's area in the Discourse forum: its parent category and its two groups.
    create_table :portal_class_forums do |t|
      t.integer :clazz_id, null: false
      t.integer :discourse_category_id, null: false
      t.integer :discourse_group_id, null: false
      t.integer :discourse_teacher_group_id, null: false
      t.timestamps
    end
    add_index :portal_class_forums, :clazz_id, unique: true

    # One forum (a Discourse subcategory) inside a class's area.
    create_table :portal_class_forum_categories do |t|
      t.integer :class_forum_id, null: false
      t.string :name, null: false
      t.integer :discourse_category_id, null: false
      t.integer :position, null: false, default: 0
      t.datetime :closed_at
      t.timestamps
    end
    add_index :portal_class_forum_categories, :class_forum_id
  end
end
