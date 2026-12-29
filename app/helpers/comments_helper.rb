# frozen_string_literal: true

module CommentsHelper
  def visible_comments( parent )
    return parent.comments if is_admin? || is_curator?

    parent.comments.select do | c |
      !c.content_removed_for?( current_user ) && ( !c.flagged? || c.user_id == current_user&.id )
    end
  end

  def comment_action_links( comment )
    return [] unless logged_in?

    hidden = comment.hidden?
    mine = is_me?( comment.user )
    comments_disabled = comment.parent.try( :prefers_no_comments? )
    can_edit = mine && !hidden && !comments_disabled
    can_delete = !hidden && ( mine || comment.deletable_by?( current_user ) )
    can_toggle_hidden = hidden ? comment.unhideable_by?( current_user ) : comment.hideable_by?( current_user )

    edit_link = can_edit && link_to( t( :edit ), edit_comment_path( comment ) )
    delete_link = can_delete && link_to( t( :delete ), comment,
      data: { confirm: t( :are_you_sure_you_want_to_delete_this ) },
      method: :delete,
      id: "delete_comment_#{comment.id}_button" )
    flag_link = link_to( t( :flag ), new_flag_path( comment_id: comment ), class: "flaglink" )
    hide_link = can_toggle_hidden && link_to( t( hidden ? :unhide_content : :hide ), hide_comment_path( comment ) )

    [edit_link, delete_link, flag_link, hide_link].select( &:present? )
  end
end
