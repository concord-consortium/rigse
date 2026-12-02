# Creates and maintains a class's area in the Discourse forum:
#   - group class-<id> (everyone in the class) and class-<id>-t (its teachers), whose
#     memberships DiscourseConnect keeps in step at sign-in, and DiscoursePushUserJob
#     and DiscourseSyncClassJob push when the roster changes
#   - a parent category visible only to those groups, moderated by the teachers' group
#   - one subcategory per forum the teacher adds
# Category and group calls happen in the request; member pushes run as jobs.
class ClassForumProvisioner
  def initialize(clazz, api: DiscourseAPI.new)
    @clazz = clazz
    @api = api
  end

  def enable!
    return @clazz.class_forum if @clazz.class_forum
    members = DiscourseConnect.class_group(@clazz)
    teachers = DiscourseConnect.teacher_group(@clazz)
    group_id = @api.ensure_group(members, @clazz.name.to_s[0, 100])
    teacher_group_id = @api.ensure_group(teachers, "#{@clazz.name.to_s[0, 85]} (teachers)")
    category_id = adopt_category(members, teachers, teacher_group_id) ||
                  @api.create_category(name: category_name, slug: members,
                                       group_names: [members, teachers], moderating_group_id: teacher_group_id)
    forum = @clazz.create_class_forum!(discourse_category_id: category_id, discourse_group_id: group_id,
                                       discourse_teacher_group_id: teacher_group_id)
    DiscourseSyncClassJob.perform_later(@clazz.id)
    forum
  end

  def add_forum!(name)
    forum = @clazz.class_forum or raise DiscourseAPI::Error, "the forum is not turned on for this class"
    category = forum.categories.build(name: name.to_s.strip, position: forum.categories.size)
    return category unless category.valid?
    category.discourse_category_id = @api.create_category(
      name: category.name,
      group_names: [DiscourseConnect.class_group(@clazz), DiscourseConnect.teacher_group(@clazz)],
      moderating_group_id: forum.discourse_teacher_group_id,
      parent_id: forum.discourse_category_id)
    category.save!
    send_positions(forum)
    category
  end

  # Moves a forum one place up (offset -1) or down (+1) in the class's list.
  def move_forum!(category, offset)
    forum = category.class_forum
    list = forum.categories.to_a
    from = list.index(category)
    to = from + offset
    return if to.negative? || to >= list.size
    list[from], list[to] = list[to], list[from]
    list.each_with_index { |c, i| c.update!(position: i) unless c.position == i }
    send_positions(forum)
  end

  # Deletes an empty forum. Returns false, changing nothing, when it has topics: Discourse
  # refuses, and a forum with posts should be closed instead so the discussion is kept.
  def delete_forum!(category)
    return false unless @api.delete_category(category.discourse_category_id)
    category.destroy!
    true
  end

  def rename_forum!(category, name)
    category.name = name.to_s.strip
    return category unless category.valid?
    @api.update_category(category.discourse_category_id, name: category.name)
    category.save!
    category
  end

  # A closed forum stays readable by the class, and only its teachers can post in it.
  def close_forum!(category)
    set_student_access(category, DiscourseAPI::READ_ONLY)
    category.update!(closed_at: Time.current)
  end

  def reopen_forum!(category)
    set_student_access(category, DiscourseAPI::FULL)
    category.update!(closed_at: nil)
  end

  # Pushes every class member to Discourse (see DiscourseAPI#push_user), so the class
  # can use the forum before anyone signs in again.
  def sync_members
    users = @clazz.teachers.map(&:user) + @clazz.students.map(&:user)
    users.compact.uniq.each { |user| @api.push_user(user) }
  end

  private

  def send_positions(forum)
    @api.reorder_categories(forum.categories.reload.each_with_index.to_h { |c, i| [c.discourse_category_id, i] })
  end

  def set_student_access(category, level)
    @api.update_category(category.discourse_category_id, permissions: {
      DiscourseConnect.class_group(@clazz) => level,
      DiscourseConnect.teacher_group(@clazz) => DiscourseAPI::FULL
    })
  end

  # A category already in Discourse under this class's slug (made by hand, or left from
  # an earlier portal database) is taken over rather than duplicated: it is restricted
  # to the class's groups and moderated by its teachers. Returns its id, or nil.
  def adopt_category(members, teachers, teacher_group_id)
    category_id = @api.category_id_for_slug(members) or return nil
    @api.update_category(category_id, permissions: { members => DiscourseAPI::FULL, teachers => DiscourseAPI::FULL },
                                      moderating_group_ids: [teacher_group_id])
    category_id
  end

  # Discourse category names are limited to 50 characters.
  def category_name
    @clazz.name.to_s[0, 50]
  end
end
