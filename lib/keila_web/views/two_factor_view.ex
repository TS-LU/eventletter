defmodule KeilaWeb.TwoFactorView do
  use KeilaWeb, :view

  @doc false
  def error_text(:wrong_password, _lock_minutes),
    do: dgettext("two_factor", "The password is not correct.")

  def error_text(:invalid_code, _lock_minutes),
    do: dgettext("two_factor", "The code is not correct or was already used.")

  def error_text(:locked, lock_minutes),
    do:
      dgettext(
        "two_factor",
        "Too many wrong codes. Please wait %{minutes} minutes before you try again.",
        minutes: lock_minutes
      )

  def error_text(:not_enabled, _lock_minutes),
    do: dgettext("two_factor", "Two-factor sign-in is not on.")

  def error_text(_, _), do: nil

  @doc false
  def password_and_code(assigns) do
    ~H"""
    <div class="flex flex-col">
      {label(@f, :password, dgettext("two_factor", "Current password"), for: "#{@id}_password")}
      {password_input(@f, :password,
        id: "#{@id}_password",
        class: "text-black",
        autocomplete: "current-password",
        required: true
      )}
    </div>
    <div class="flex flex-col">
      {label(@f, :code, dgettext("two_factor", "Code from the app or recovery code"),
        for: "#{@id}_code"
      )}
      {text_input(@f, :code,
        id: "#{@id}_code",
        class: "text-black max-w-xs",
        autocomplete: "one-time-code",
        autocapitalize: "none",
        autocorrect: "off",
        spellcheck: "false",
        required: true,
        maxlength: 20
      )}
    </div>
    """
  end
end
