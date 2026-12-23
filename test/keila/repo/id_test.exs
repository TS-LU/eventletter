defmodule Keila.IdTest do
  use ExUnit.Case, async: true
  alias Keila.Contacts.Form
  alias Keila.Mailings.Campaign

  test "the current form is read" do
    {:ok, encoded} = Form.Id.encode(7)
    assert "nfrm_" <> _ = encoded
    assert Form.Id.decode(encoded) == {:ok, 7}
  end

  # Links in emails and on websites hold these ids, so the alphabet, the length
  # and the prefix must not change. The salt of the test environment is empty.
  test "ids are built as before" do
    assert Form.Id.encode(7) == {:ok, "nfrm_wpaqGdMW"}
  end

  test "the form that Keila used before 0.11.1 is not read" do
    old =
      Hashids.new(
        alphabet: "abcdefghijkmnopqrstuvwxyz23456789ABCDEFGHJKLMNPQRSTUVWXYZ_",
        salt: "bF4QzDjqV",
        min_len: 8
      )

    assert Form.Id.decode("frm_" <> Hashids.encode(old, 7)) == :error
    assert Campaign.Id.decode("mc_" <> Hashids.encode(old, 7)) == :error
  end
end
