defmodule KeilaWeb.PublicAddressTest do
  use KeilaWeb.ConnCase
  alias Keila.{Contacts, PublicAddress, Repo}

  @endpoint KeilaWeb.Endpoint

  setup %{conn: conn} do
    {conn, project} = with_login_and_project(conn)
    form = insert!(:contacts_form, project_id: project.id, settings: %{captcha_required: false})
    %{conn: conn, project: project, form: form}
  end

  # As the migration leaves what existed before it.
  defp old!(record),
    do: record |> Ecto.Changeset.change(id_address: true) |> Repo.update!()

  defp root_group_id, do: Keila.Auth.root_group().id

  defp status(path), do: get(build_conn(), path).status

  defp not_found?(path) do
    assert_error_sent(404, fn -> get(build_conn(), path) end)
  end

  test "a new form opens with its key only", %{form: form} do
    assert form.public_key =~ ~r/\A[0-9a-f]{32}\z/
    assert PublicAddress.segment(form) == form.public_key
    assert status("/forms/#{form.public_key}") == 200
    assert not_found?("/forms/#{form.id}")
    assert not_found?("/forms/unknown")
  end

  test "a form from before keeps its address until it is switched off", context do
    %{conn: conn, project: project, form: form} = context
    form = old!(form)
    assert PublicAddress.segment(form) == to_string(form.id)
    assert status("/forms/#{form.id}") == 200
    assert status("/forms/#{form.public_key}") == 200

    path = "/projects/#{project.id}/forms/#{form.id}/address"
    assert redirected_to(post(conn, path <> "?enabled=false"))
    assert not_found?("/forms/#{form.id}")
    assert status("/forms/#{form.public_key}") == 200
    assert PublicAddress.segment(Contacts.get_form(form.id)) == form.public_key

    assert redirected_to(post(conn, path <> "?enabled=true"))
    assert status("/forms/#{form.id}") == 200
  end

  test "a new form cannot get an address with the id", context do
    %{conn: conn, project: project, form: form} = context
    path = "/projects/#{project.id}/forms/#{form.id}/address?enabled=true"
    assert_error_sent(404, fn -> post(conn, path) end)
    assert Contacts.get_form(form.id).id_address == nil
  end

  test "the form of another project cannot be changed", %{conn: conn, project: project} do
    other_project = insert!(:project, group: insert!(:group, parent_id: root_group_id()))
    other = insert!(:contacts_form, project_id: other_project.id) |> old!()
    path = "/projects/#{project.id}/forms/#{other.id}/address?enabled=false"
    assert_error_sent(404, fn -> post(conn, path) end)
    assert Contacts.get_form(other.id).id_address == true
  end

  test "a wrong signature does not show the key", %{form: form} do
    {:ok, unknown} = Keila.Contacts.FormParams.Id.encode(0)
    path = "/double-opt-in/#{form.id}/#{unknown}/wrong"
    assert not_found?(path)
    assert_error_sent(404, fn -> post(build_conn(), path) end)
  end

  test "an old confirmation link does not show the new address", %{form: form} do
    form = old!(form)
    {:ok, form} = PublicAddress.set_id_address(form, false)
    {:ok, used} = Keila.Contacts.FormParams.Id.encode(0)
    hmac = Contacts.double_opt_in_hmac(form.id, used)

    body = get(build_conn(), "/double-opt-in/#{form.id}/#{used}/#{hmac}").resp_body
    refute body =~ form.public_key
  end

  test "an archive page and a registration page behave the same", %{project: project} do
    campaign =
      insert!(:mailings_campaign,
        project_id: project.id,
        public_link_enabled: true,
        sent_at: DateTime.utc_now(:second)
      )

    assert not_found?("/archive/#{campaign.id}")
    assert status("/archive/#{campaign.public_key}") == 200
    old!(campaign)
    assert status("/archive/#{campaign.id}") == 200

    assert PublicAddress.resolve(Keila.Events.Event, "nev_unknown") == nil
  end
end
