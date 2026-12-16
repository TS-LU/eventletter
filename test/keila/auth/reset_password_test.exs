defmodule Keila.Auth.ResetPasswordTest do
  use Keila.DataCase, async: true

  alias Keila.Auth

  setup do
    user = insert!(:activated_user)
    {:ok, token} = Auth.create_token(%{user_id: user.id, scope: "auth.reset"})
    {:ok, user: user, key: token.key}
  end

  test "changes the password once for one link", %{user: user, key: key} do
    assert {:ok, _} = Auth.reset_password(key, %{"password" => "FirstPassword123"})
    assert :error = Auth.reset_password(key, %{"password" => "SecondPassword123"})

    assert Auth.find_user_by_credentials(%{
             "email" => user.email,
             "password" => "FirstPassword123"
           })
  end

  test "keeps the link after a password that is refused", %{key: key} do
    assert {:error, %Ecto.Changeset{}} = Auth.reset_password(key, %{"password" => "short"})
    assert Auth.find_token(key, "auth.reset")
    assert {:ok, _} = Auth.reset_password(key, %{"password" => "FirstPassword123"})
  end

  test "signs out the browser sessions", %{user: user, key: key} do
    {:ok, session} = Auth.create_token(%{user_id: user.id, scope: "web.session"})

    assert {:ok, _} = Auth.reset_password(key, %{"password" => "FirstPassword123"})
    refute Auth.find_token(session.key, "web.session")
  end
end
