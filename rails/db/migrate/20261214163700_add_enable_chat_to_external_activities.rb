class AddEnableChatToExternalActivities < ActiveRecord::Migration[8.0]
  def change
    # When true, Activity Player launches of this material carry chat=true, which turns on its AI tutor chat.
    add_column :external_activities, :enable_chat, :boolean, default: false, null: false
  end
end
