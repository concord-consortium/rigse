require 'spec_helper'

RSpec.describe 'Discourse jobs' do
  include_context 'discourse configured'

  let(:api) { instance_double(DiscourseAPI, push_user: 'someone') }
  before { allow(DiscourseAPI).to receive(:new).and_return(api) }

  describe DiscoursePushUserJob do
    it 'pushes the user' do
      user = FactoryBot.create(:user)
      DiscoursePushUserJob.new.perform(user.id)
      expect(api).to have_received(:push_user).with(user)
    end

    it 'skips a user who no longer exists' do
      DiscoursePushUserJob.new.perform(0)
      expect(api).not_to have_received(:push_user)
    end
  end

  describe DiscourseSyncClassJob do
    let(:teacher) { FactoryBot.create(:portal_teacher) }
    let(:clazz) { teacher.clazzes.first }

    it 'pushes every member of a class with a forum' do
      clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
      DiscourseSyncClassJob.new.perform(clazz.id)
      expect(api).to have_received(:push_user).with(teacher.user)
    end

    it 'does nothing for a class without a forum' do
      DiscourseSyncClassJob.new.perform(clazz.id)
      expect(api).not_to have_received(:push_user)
    end
  end
end
