class AddEnableChatToExternalActivities < ActiveRecord::Migration[8.0]
  def change
    # Adds chat=true to this material's Activity Player launch URLs, which turns on its AI tutor chat.
    add_column :external_activities, :enable_chat, :boolean, default: false, null: false
  end
end
