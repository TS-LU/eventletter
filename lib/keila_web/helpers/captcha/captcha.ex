defmodule KeilaWeb.Captcha do
  @moduledoc """
  Helper module for handling captchas.

  ## Configuration
  Eventletter: a captcha needs a site key and a secret key. Without both, no
  widget is shown and nothing is checked.
  """

  use PhoenixHTMLHelpers

  @default_urls [
    hcaptcha: [
      verify: "https://hcaptcha.com/siteverify",
      script: "https://hcaptcha.com/1/api.js"
    ],
    friendly_captcha: [
      verify: "https://api.friendlycaptcha.com/api/v1/siteverify",
      script: "https://unpkg.com/friendly-challenge@0.9.11/widget.module.min.js"
    ]
  ]

  # Eventletter: no captcha without keys
  @spec enabled?() :: boolean()
  def enabled?() do
    Enum.all?([:site_key, :secret_key], &(config()[&1] not in [nil, ""]))
  end

  def captcha_tag() do
    if enabled?(), do: widget(), else: []
  end

  defp widget() do
    [
      content_tag(:div, nil,
        class: div_class(),
        data_sitekey: config()[:site_key],
        data_theme: "dark"
      ),
      content_tag(:script, nil, src: script_url(), async: true, defer: true)
    ]
  end

  @spec get_captcha_response(map()) :: String.t() | nil
  def get_captcha_response(params) when is_map(params) do
    if enabled?(), do: params[response_param()]
  end

  @spec captcha_valid?(String.t()) :: boolean()
  def captcha_valid?(response) do
    cond do
      not enabled?() -> true
      response in [nil, ""] -> false
      true -> verify(response)
    end
  end

  defp verify(response) do
    request_opts = [request_body(response), receive_timeout: 5_000]

    with {:ok, %{body: %{"success" => true}}} <- Req.post(verify_url(), request_opts) do
      true
    else
      _other -> false
    end
  end

  defp request_body(response) do
    config = config()

    case config[:provider] do
      :hcaptcha ->
        {:form, [sitekey: config[:site_key], secret: config[:secret_key], response: response]}

      :friendly_captcha ->
        {:form, [sitekey: config[:site_key], secret: config[:secret_key], solution: response]}
    end
  end

  defp verify_url() do
    config = config()

    case config[:verify_url] do
      nil -> @default_urls[config[:provider]][:verify]
      verify_url -> verify_url
    end
  end

  defp script_url() do
    config = config()

    case config[:script_url] do
      nil -> @default_urls[config[:provider]][:script]
      verify_url -> verify_url
    end
  end

  defp div_class() do
    case config()[:provider] do
      :hcaptcha -> "h-captcha"
      :friendly_captcha -> "frc-captcha"
    end
  end

  defp response_param() do
    case config()[:provider] do
      :hcaptcha -> "h-captcha-response"
      :friendly_captcha -> "frc-captcha-solution"
    end
  end

  defp config() do
    Application.get_env(:keila, KeilaWeb.Captcha) || []
  end
end
