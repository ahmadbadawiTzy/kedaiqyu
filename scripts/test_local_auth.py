"""Run auth integration checks against the local KedaiQyu Supabase stack."""
from concurrent.futures import ThreadPoolExecutor
import json
import secrets
import subprocess
import urllib.error
import urllib.request
import uuid


def main():
    config = json.loads(subprocess.check_output(
        ["supabase", "status", "-o", "json"], text=True
    ))
    base_url = config["API_URL"]
    if base_url != "http://127.0.0.1:55431":
        raise RuntimeError("Use the local KedaiQyu project on port 55431.")
    api_key = config.get("PUBLISHABLE_KEY") or config["ANON_KEY"]
    marker = uuid.uuid4().hex
    email = f"auth-test-{marker}@example.net"
    old_password, new_password = secrets.token_urlsafe(18), secrets.token_urlsafe(18)

    def request(method, path, payload=None, token=None, expected=(200,)):
        headers = {"apikey": api_key, "Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        data = json.dumps(payload).encode() if payload is not None else None
        req = urllib.request.Request(base_url + path, data, headers, method=method)
        try:
            response = urllib.request.urlopen(req, timeout=10)
        except urllib.error.HTTPError as error:
            response = error
        with response:
            body = response.read()
            result = json.loads(body) if body else {}
            assert response.status in expected, (
                method, path, response.status, result.get("code"), result.get("error_code")
            )
            return result

    def login(password, expected=(200,)):
        return request(
            "POST", "/auth/v1/token?grant_type=password",
            {"email": email, "password": password}, expected=expected,
        )

    session = request("POST", "/auth/v1/signup", {
        "email": email, "password": old_password,
        "data": {"nama": "Local auth test", "business_name": "Auth test", "role": "admin"},
    })
    token = session["access_token"]
    user_id = session["user"]["id"]
    assert token and session["refresh_token"], "Signup did not return a session"
    print("PASS signup creates a session")

    before_bootstrap = request("GET", "/rest/v1/business_members?select=role", token=token)
    assert before_bootstrap == [], "User metadata granted membership"
    business = request("POST", "/rest/v1/rpc/create_business_for_current_user", {
        "p_nama_usaha": "Auth test", "p_nama": "Local auth test",
    }, token=token)
    memberships = request("GET", "/rest/v1/business_members?select=role,business_id,user_id",
                          token=token)
    assert memberships == [{"role": "owner", "business_id": business, "user_id": user_id}]
    print("PASS metadata grants no membership and bootstrap provisions only the user's business")

    def rpc(name, payload, access_token, expected=(200,)):
        return request("POST", f"/rest/v1/rpc/{name}", payload, token=access_token,
                       expected=expected)

    username = f"cashier-{marker}"
    invitation = rpc("create_cashier_account", {
        "p_business_id": business, "p_username": username,
        "p_password": new_password, "p_nama": "Pending test cashier",
    }, token)
    code = invitation["code"]
    assert len(code) == 14 and code.count("-") == 2
    cashier = request("POST", "/auth/v1/token?grant_type=password", {
        "email": f"{username}@cashier.kedaiqyu.app", "password": new_password,
    })
    cashier_token = cashier["access_token"]
    assert cashier["user"]["id"] == invitation["user_id"]

    def redeem(invite_code, confirm=False, access_token=cashier_token):
        return rpc("redeem_cashier_invitation", {
            "p_code": invite_code, "p_confirm": confirm,
        }, access_token)

    def manage(cancel):
        return rpc("manage_cashier_invitation", {
            "p_business_id": business, "p_user_id": invitation["user_id"],
            "p_cancel": cancel,
        }, token)

    assert request("GET", "/rest/v1/businesses?select=id", token=cashier_token) == []
    rpc("create_business_for_current_user", {"p_nama_usaha": "Forbidden"},
        cashier_token, expected=(403,))
    rpc("list_cashier_invitations", {"p_business_id": business},
        cashier_token, expected=(403,))
    assert redeem(code, access_token=token)["status"] == "invalid"
    assert redeem(code.lower().replace("-", "")) == {
        "status": "preview", "business_name": "Auth test",
    }
    assert request("GET", "/rest/v1/businesses?select=id", token=cashier_token) == []
    assert manage(True)["status"] == "cancelled"
    assert redeem(code)["status"] == "invalid"
    new_code = manage(False)["code"]
    assert new_code != code and redeem(code)["status"] == "invalid"
    print("PASS sign-in and preview grant no access, and rotation invalidates the old code")

    with ThreadPoolExecutor(max_workers=2) as workers:
        results = list(workers.map(lambda _: redeem(new_code, confirm=True), range(2)))
    assert results == [{"status": "joined", "business_id": business}] * 2
    assert request("GET", "/rest/v1/business_members?select=role,business_id,user_id",
                   token=cashier_token) == [{
        "role": "cashier", "business_id": business, "user_id": invitation["user_id"],
    }]
    assert not rpc("list_cashier_invitations", {"p_business_id": business}, token)
    print("PASS concurrent redemption grants exactly one cashier membership")

    limited_name = f"limited-{marker}"
    limited = rpc("create_cashier_account", {
        "p_business_id": business, "p_username": limited_name,
        "p_password": new_password, "p_nama": "Limited test cashier",
    }, token)
    limited_token = request("POST", "/auth/v1/token?grant_type=password", {
        "email": f"{limited_name}@cashier.kedaiqyu.app", "password": new_password,
    })["access_token"]
    for _ in range(5):
        assert redeem("wrong", access_token=limited_token)["status"] == "invalid"
    assert redeem(limited["code"], confirm=True, access_token=limited_token)["status"] == "limited"
    print("PASS five failed attempts persist and temporarily block redemption")

    login("wrong-" + old_password, expected=(400,))
    verified = login(old_password)
    assert verified["user"]["id"] == user_id
    request("PUT", "/auth/v1/user", {
        "password": new_password, "current_password": old_password,
    }, token=verified["access_token"])
    login(old_password, expected=(400,))
    current = login(new_password)
    print("PASS rejects wrong password and accepts the updated password")

    request("POST", "/auth/v1/logout", token=current["access_token"], expected=(204,))
    request("POST", "/auth/v1/token?grant_type=refresh_token", {
        "refresh_token": current["refresh_token"],
    }, expected=(400, 401))
    print("PASS logout revokes the refresh token")


if __name__ == "__main__":
    main()
