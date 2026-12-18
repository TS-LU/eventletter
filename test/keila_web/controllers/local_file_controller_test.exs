defmodule KeilaWeb.LocalFileControllerTest do
  use KeilaWeb.ConnCase, async: false
  use Keila.FileCase

  @test_file "test/keila/files/keila.png"

  @tag :files
  test "a deleted project stops serving its uploads", %{conn: conn} do
    project = insert!(:project, group: insert!(:group))
    {:ok, image} = Files.store_file(project.id, @test_file, filename: "image.png")
    url = Files.get_file_url(image.uuid) |> URI.parse() |> Map.fetch!(:path)
    {:ok, path} = Files.StorageAdapters.Local.get_path(image)
    assert conn |> get(url) |> response(200)
    :ok = Keila.Projects.delete_project(project.id)
    assert conn |> get(url) |> response(404)

    for _ <- 1..2 do
      assert :ok = Files.DeleteOrphanWorker.perform(%Oban.Job{args: %{"uuid" => image.uuid}})
    end

    refute File.exists?(path)
    refute Files.get_file(image.uuid)
  end

  @tag :files
  test "Serve file", %{conn: conn} do
    group = insert!(:group)
    project = insert!(:project, group: group)

    assert {:ok, file} =
             Files.store_file(project.id, @test_file,
               filename: "keila.png",
               type: "image/png"
             )

    path = Files.get_file_url(file.uuid) |> URI.parse() |> Map.fetch!(:path)

    assert File.read!(@test_file) == conn |> get(path) |> response(200)

    assert :ok == Files.delete_file(file.uuid)

    assert conn |> get(path) |> response(404)
  end
end
