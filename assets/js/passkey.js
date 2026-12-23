// Passkeys as a second factor (ADR 0014) and as a sign-in of their own
// (ADR 0039): talks to navigator.credentials and to the server. No
// dependencies; loaded only on the sign-in page, the code step and in the
// two-factor settings.

const toBuffer = (value) => {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = base64 + "=".repeat((4 - (base64.length % 4)) % 4);
  return Uint8Array.from(atob(padded), (c) => c.charCodeAt(0)).buffer;
};

const toText = (buffer) =>
  btoa(String.fromCharCode(...new Uint8Array(buffer)))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/, "");

const request = async (root, url, body) => {
  const response = await fetch(url, {
    method: body ? "POST" : "GET",
    credentials: "same-origin",
    headers: {
      "content-type": "application/json",
      "x-csrf-token": root.dataset.csrf,
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await response.json().catch(() => ({}));
  return { ok: response.ok, data };
};

const show = (root, key) => {
  const box = root.querySelector("[data-passkey-message]");
  box.textContent = root.dataset[`msg${key}`] || root.dataset.msgGeneric;
  box.hidden = false;
};

const camel = (code) =>
  (code || "generic").replace(/(^|_)(\w)/g, (_, __, c) => c.toUpperCase());

const login = async (root) => {
  const options = await request(root, root.dataset.optionsUrl);
  if (!options.ok) return show(root, "Generic");

  const o = options.data;
  const credential = await navigator.credentials.get({
    publicKey: {
      challenge: toBuffer(o.challenge),
      rpId: o.rpId,
      timeout: o.timeout,
      userVerification: o.userVerification,
      allowCredentials: o.allowCredentials.map((c) => ({ type: c.type, id: toBuffer(c.id) })),
    },
  });
  const r = credential.response;
  const result = await request(root, root.dataset.submitUrl, {
    id: toText(credential.rawId),
    authenticatorData: toText(r.authenticatorData),
    clientDataJSON: toText(r.clientDataJSON),
    signature: toText(r.signature),
  });
  if (result.data.redirect) return window.location.assign(result.data.redirect);
  show(root, camel(result.data.error));
};

// Sign-in without email address and password: the browser offers the passkeys
// it has stored for this site.
const signIn = async (root) => {
  const options = await request(root, root.dataset.optionsUrl, {});
  if (!options.ok) return show(root, "Generic");

  const o = options.data;
  const credential = await navigator.credentials.get({
    publicKey: {
      challenge: toBuffer(o.challenge),
      rpId: o.rpId,
      timeout: o.timeout,
      userVerification: o.userVerification,
      allowCredentials: [],
    },
  });
  const r = credential.response;
  const remember = document.querySelector('input[type="checkbox"][name="user[remember]"]');
  const result = await request(root, root.dataset.submitUrl, {
    id: toText(credential.rawId),
    authenticatorData: toText(r.authenticatorData),
    clientDataJSON: toText(r.clientDataJSON),
    signature: toText(r.signature),
    userHandle: r.userHandle ? toText(r.userHandle) : null,
    remember: remember ? remember.checked : false,
  });
  if (result.data.redirect) return window.location.assign(result.data.redirect);
  show(root, camel(result.data.error));
};

const register = async (root) => {
  const name = root.querySelector("[name=name]").value;
  const password = root.querySelector("[name=password]").value;
  const code = root.querySelector("[name=code]").value;
  const options = await request(root, root.dataset.optionsUrl);
  if (!options.ok) return show(root, "Generic");

  const o = options.data;
  const credential = await navigator.credentials.create({
    publicKey: {
      challenge: toBuffer(o.challenge),
      rp: o.rp,
      user: { id: toBuffer(o.user.id), name: o.user.name, displayName: o.user.displayName },
      pubKeyCredParams: o.pubKeyCredParams,
      timeout: o.timeout,
      attestation: o.attestation,
      extensions: o.extensions,
      excludeCredentials: o.excludeCredentials.map((c) => ({ type: c.type, id: toBuffer(c.id) })),
      authenticatorSelection: o.authenticatorSelection,
    },
  });
  const r = credential.response;
  // Whether the device stored the passkey, so that it can be offered later
  // without an email address. Browsers that do not say leave it out.
  const extensions = credential.getClientExtensionResults
    ? credential.getClientExtensionResults()
    : {};
  const result = await request(root, root.dataset.submitUrl, {
    discoverable: extensions.credProps ? extensions.credProps.rk : undefined,
    name,
    password,
    code,
    attestationObject: toText(r.attestationObject),
    clientDataJSON: toText(r.clientDataJSON),
  });
  if (result.data.redirect) return window.location.assign(result.data.redirect);
  show(root, camel(result.data.error));
};

const actions = { login, register, "sign-in": signIn };

document.querySelectorAll("[data-passkey]").forEach((root) => {
  const button = root.querySelector("[data-passkey-start]");
  const kind = root.dataset.passkey;
  const run = actions[kind];

  if (!window.PublicKeyCredential) {
    // The button on the sign-in page stays hidden
    if (kind === "sign-in") return;
    button.disabled = true;
    show(root, "Unsupported");
    return;
  }

  root.hidden = false;

  button.addEventListener("click", async () => {
    root.querySelector("[data-passkey-message]").hidden = true;
    button.disabled = true;
    try {
      await run(root);
    } catch (error) {
      // The person cancelled the dialog of the browser, or the device refused
      show(root, error && error.name === "NotAllowedError" ? "Cancelled" : "Generic");
    } finally {
      button.disabled = false;
      button.focus();
    }
  });
});
