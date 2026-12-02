require 'spec_helper'

# Roster changes in a class with a forum queue pushes to Discourse.
RSpec.describe 'class forum roster changes' do
  include_context 'discourse configured'

  let(:teacher) { FactoryBot.create(:portal_teacher) }
  let(:clazz) { teacher.clazzes.first }
  let(:student) { FactoryBot.create(:full_portal_student) }

  before do
    allow(DiscoursePushUserJob).to receive(:perform_later)
    allow(DiscourseSyncClassJob).to receive(:perform_later)
  end

  context 'with the forum on' do
    before { clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41) }

    it 'pushes a student who joins and again when they leave' do
      student.clazzes << clazz
      expect(DiscoursePushUserJob).to have_received(:perform_later).with(student.user.id).once
      Portal::StudentClazz.find_by(student: student, clazz: clazz).destroy
      expect(DiscoursePushUserJob).to have_received(:perform_later).with(student.user.id).twice
    end

    it 'pushes a teacher added to the class' do
      other = FactoryBot.create(:portal_teacher)
      Portal::TeacherClazz.create!(teacher: other, clazz: clazz)
      expect(DiscoursePushUserJob).to have_received(:perform_later).with(other.user.id)
    end

    it 'syncs the class when it is archived, but not on other edits' do
      clazz.update!(name: 'Renamed')
      expect(DiscourseSyncClassJob).not_to have_received(:perform_later)
      clazz.update!(is_archived: true)
      expect(DiscourseSyncClassJob).to have_received(:perform_later).with(clazz.id).once
    end
  end

  context 'with no forum' do
    it 'pushes nobody' do
      student.clazzes << clazz
      clazz.update!(is_archived: true)
      expect(DiscoursePushUserJob).not_to have_received(:perform_later)
      expect(DiscourseSyncClassJob).not_to have_received(:perform_later)
    end
  end
end
