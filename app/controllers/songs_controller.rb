# frozen_string_literal: true

class SongsController < InertiaController
  # Editing is for the owner and the members of the groups it's shared with
  # (Song#editable_by?); deleting and starring stay the owner's.
  before_action :set_editable_song, only: %i[edit update]
  before_action :set_owned_song, only: %i[destroy toggle_setlist]
  before_action :set_viewable_song, only: %i[show stage]

  def index
    render inertia: "songs/index", props: {
      songs: current_user_songs.alphabetical.map { |s| s.summary_json(Current.user) }
    }
  end

  # Viewable by the owner or by anyone in a group the song is shared with.
  def show
    setlists = Current.user.setlists.order(:name).to_a
    with_song = SetlistSong.where(setlist: setlists, song: @song).pluck(:setlist_id).to_set
    render inertia: "songs/show", props: {
      song: @song.detail_json(Current.user),
      # The viewer's own setlists, for "Add to setlist".
      my_setlists: setlists.map { |s| { id: s.id, name: s.name, slug: s.slug, has_song: with_song.include?(s.id) } }
    }
  end

  def new
    render inertia: "songs/new"
  end

  def create
    @song = Current.user.songs.new(song_params)

    if @song.save
      redirect_to song_path(@song), notice: "Song saved"
    else
      redirect_to new_song_path, inertia: { errors: @song.errors }
    end
  end

  def edit
    render inertia: "songs/edit", props: { song: @song.detail_json(Current.user) }
  end

  def update
    # Someone else saved it since this editor was opened: don't quietly
    # overwrite their changes.
    if stale_edit?
      redirect_to edit_song_path(@song), inertia: { errors: { base: [
        "Someone saved this song while you were editing it. Your changes are still here -- " \
        "copy anything you need, then reload the page to see theirs and edit again."
      ] } }
      return
    end

    if @song.update(song_params)
      redirect_to song_path(@song), notice: "Song updated"
    else
      redirect_to edit_song_path(@song), inertia: { errors: @song.errors }
    end
  end

  def destroy
    @song.destroy!
    redirect_to songs_path, notice: "Song deleted"
  end

  def toggle_setlist
    @song.update!(in_setlist: !@song.in_setlist)
    redirect_back fallback_location: songs_path
  end

  # Stage Mode. With an :id, runs a single song (yours, or one shared into
  # a group you're in). Without one, runs your own starred setlist.
  def stage
    if @song
      render inertia: "songs/stage", props: { songs: [ @song.detail_json(Current.user) ], single: true }
    else
      render inertia: "songs/stage", props: {
        songs: current_user_songs.in_setlist.alphabetical.map { |s| s.detail_json(Current.user) },
        single: false
      }
    end
  end

  private

  def set_owned_song
    @song = current_user_songs.find_by!(slug: params[:id])
  end

  # Their own song first, if two share a slug.
  def set_editable_song
    @song = current_user_songs.find_by(slug: params[:id]) ||
      Song.accessible_to(Current.user).find_by!(slug: params[:id])
    raise ActiveRecord::RecordNotFound unless @song.editable_by?(Current.user)
  end

  def stale_edit?
    opened = params[:edited_from].presence
    opened.present? && @song.updated_at&.iso8601(6) != opened
  end

  def set_viewable_song
    @song = Song.accessible_to(Current.user).find_by!(slug: params[:id]) if params[:id]
  end

  def current_user_songs
    Current.user.songs
  end

  def song_params
    params.permit(:title, :artist, :key, :capo, :tempo, :body)
  end
end
