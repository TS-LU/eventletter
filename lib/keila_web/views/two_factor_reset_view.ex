defmodule KeilaWeb.TwoFactorResetView do
  use KeilaWeb, :view

  @doc false
  def error_text(:own_account, _lock_minutes),
    do:
      dgettext(
        "two_factor",
        "You cannot reset your own second factor here. Use your account settings instead."
      )

  def error_text(:no_own_factor, _lock_minutes),
    do:
      dgettext(
        "two_factor",
        "Set up your own second factor first in your account settings. Only then can you reset the second factor of others."
      )

  def error_text(:not_enabled, _lock_minutes),
    do: dgettext("two_factor", "This user has no second factor.")

  def error_text(:rate_limited, _lock_minutes),
    do: dgettext("two_factor", "Too many attempts. Please wait a few minutes.")

  def error_text(error, lock_minutes), do: KeilaWeb.TwoFactorView.error_text(error, lock_minutes)
end
