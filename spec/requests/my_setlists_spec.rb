# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Personal setlists", type: :request do
  fixtures :users

  let(:me) { users(:one) }
  let(:bandmate) { users(:two) }
  let!(:mine) { me.songs.create!(title: "Magsayawan", body: "[Verse]\nC\nTayo ay magsaya\n") }
  let!(:theirs) { bandmate.songs.create!(title: "Annie Batungbakal", body: "C\nSi Annie\n") }
  let!(:private_song) { bandmate.songs.create!(title: "Not Shared", body: "C\nHmm\n") }
  let!(:group) do
    Group.create!(name: "The Band").tap do |g|
      g.memberships.create!(user: bandmate, role: "owner")
      g.memberships.create!(user: me, role: "member")
      g.song_shares.create!(song: theirs)
    end
  end

  def page_props
    html = response.body
    json = html[%r{<script[^>]*data-page="app"[^>]*>(.*?)</script>}m, 1] ||
      CGI.unescapeHTML(html[/data-page="([^"]*)"/, 1].to_s)
    JSON.parse(json)["props"]
  end

  before { sign_in me }

  it "lets any user create a setlist, starting with a song if they like" do
    post my_setlists_path, params: { name: "Friday gig", song_id: mine.id }
    setlist = me.setlists.find_by!(name: "Friday gig")

    expect(response).to redirect_to(my_setlist_path(setlist))
    expect(setlist.group).to be_nil
    expect(setlist.songs).to eq([ mine ])
  end

  it "draws from their own songs and songs shared with their groups -- nothing else" do
    setlist = me.setlists.create!(name: "Practice")

    post my_setlist_entries_path(setlist), params: { song_id: theirs.id }
    post my_setlist_entries_path(setlist), params: { song_id: private_song.id }

    expect(setlist.reload.songs).to eq([ theirs ])
  end

  it "reorders, removes, renames and deletes" do
    setlist = me.setlists.create!(name: "Practice")
    setlist.add_song(mine)
    setlist.add_song(theirs)
    second = setlist.setlist_songs.find_by(song: theirs)

    patch move_my_setlist_entry_path(setlist, second), params: { direction: "up" }
    expect(setlist.reload.ordered_setlist_songs.map(&:song)).to eq([ theirs, mine ])

    delete my_setlist_entry_path(setlist, second)
    expect(setlist.reload.songs).to eq([ mine ])

    patch my_setlist_path(setlist), params: { name: "Sunday set" }
    expect(setlist.reload.name).to eq("Sunday set")

    delete my_setlist_path(setlist)
    expect(Setlist.exists?(setlist.id)).to be(false)
  end

  it "runs in Stage Mode, skipping a song that's no longer shared with them" do
    setlist = me.setlists.create!(name: "Practice")
    setlist.add_song(mine)
    setlist.add_song(theirs)
    group.song_shares.find_by(song: theirs).destroy!

    get my_setlist_path(setlist)
    entries = page_props["setlist"]["entries"]
    expect(entries.map { |e| [ e["song"]["title"], e["unavailable"] ] })
      .to eq([ [ "Magsayawan", false ], [ "Annie Batungbakal", true ] ])

    get stage_my_setlist_path(setlist)
    expect(page_props["songs"].map { |s| s["title"] }).to eq([ "Magsayawan" ])
  end

  it "keeps each person's setlists to themselves" do
    theirs_setlist = bandmate.setlists.create!(name: "Bandmate's")
    get my_setlist_path(theirs_setlist)
    expect(response).to have_http_status(:not_found)
  end

  it "offers the user's setlists on a song's page" do
    setlist = me.setlists.create!(name: "Practice")
    setlist.add_song(theirs)
    get song_path(theirs)
    expect(page_props["my_setlists"]).to eq([ { "id" => setlist.id, "name" => "Practice", "slug" => "practice", "has_song" => true } ])
  end
end

RSpec.describe "Group members editing a shared song", type: :request do
  fixtures :users

  let(:owner) { users(:one) }
  let(:member) { users(:two) }
  let(:outsider) { users(:admin) } # not in the group
  let!(:song) { owner.songs.create!(title: "Magsayawan", body: "[Verse]\nC\nTayo ay magsaya\n") }
  before do
    group = Group.create!(name: "The Band")
    group.memberships.create!(user: owner, role: "owner")
    group.memberships.create!(user: member, role: "member")
    group.song_shares.create!(song: song)
  end

  it "lets any member edit the song itself" do
    sign_in member
    get edit_song_path(song)
    expect(response).to have_http_status(:success)

    patch song_path(song), params: { title: "Magsayawan (band version)", body: "[Verse]\nG\nTayo ay magsaya\n" }
    expect(response).to redirect_to(song_path(song))
    song.reload
    expect(song.title).to eq("Magsayawan (band version)")
    expect(song.body).to include("G")
    expect(song.user).to eq(owner) # still the owner's
    expect(ActivityEvent.where(action: "song_updated", user: member, subject_id: song.id)).to exist
    expect(song.detail_json(member)).to include(can_edit: true, can_edit_sync: true)
  end

  it "lets any member edit its karaoke sync and line timing" do
    sign_in member
    get song_phrasing_path(song)
    expect(response).to have_http_status(:success)

    timing = { version: 2, bpm: 100, lines: { "Verse#0" => { text: "Tayo ay magsaya", start: 1.5 } } }
    patch song_timing_path(song), params: { line_timing: timing.to_json }
    expect(song.reload.line_timing.dig("lines", "Verse#0", "start")).to eq(1.5)
  end

  it "keeps deleting, starring and sharing the owner's" do
    sign_in member
    delete song_path(song)
    expect(response).to have_http_status(:not_found)
    expect(Song.exists?(song.id)).to be(true)

    patch toggle_setlist_song_path(song)
    expect(song.reload.in_setlist).to be(false)
    expect(song.detail_json(member)).not_to have_key(:shareable_groups)
  end

  it "keeps out anyone the song isn't shared with" do
    sign_in outsider
    get edit_song_path(song)
    expect(response).to have_http_status(:not_found)
    patch song_path(song), params: { title: "Mine now" }
    expect(song.reload.title).to eq("Magsayawan")
    get song_timing_path(song)
    expect(response).to have_http_status(:not_found)
  end

  it "won't save over someone else's newer changes" do
    opened = song.updated_at.iso8601(6)
    travel 1.minute do
      song.update!(title: "Saved by the owner meanwhile")
    end

    sign_in member
    patch song_path(song), params: { title: "Member's version", edited_from: opened }
    expect(response).to redirect_to(edit_song_path(song))
    expect(song.reload.title).to eq("Saved by the owner meanwhile")

    patch song_path(song), params: { title: "Member's version", edited_from: song.updated_at.iso8601(6) }
    expect(song.reload.title).to eq("Member's version")
  end
end
