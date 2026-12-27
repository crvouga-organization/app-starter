"""Plan the real provider roots against loopback fixtures. Never apply."""
import hashlib
import json
import os
import re
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
WEB, WORKER, DOMAIN, ALIAS, PROJECT, ENV, TOKEN = [
    f"12345678-1234-4234-8234-12345678901{i}" for i in range(7)
]
MANIFEST = {"services": {
    "web": {"hostname": "web.example.org", "port": 8080, "build": {},
            "aliases": [{"hostname": "app.example.org", "zone": "example.org"}]},
    "worker": {"port": 4848, "image": "docker.io/example/worker:stable"},
}}
BINDING = {
    "repository": "owner/app", "token": "fixture", "project_id": PROJECT,
    "environment_id": ENV, "token_id": TOKEN, "services": {
        "web": {"id": WEB, "domains": {"web.example.org": DOMAIN, "app.example.org": ALIAS}},
        "worker": {"id": WORKER, "domains": {}},
    },
    "manifest_sha256": hashlib.sha256(json.dumps(
        MANIFEST, separators=(",", ":"), sort_keys=True).encode()).hexdigest(),
}


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        if self.path != "/api/v3/orgs/owner":
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(b'{"id":1,"login":"owner","type":"Organization"}')

    def do_POST(self):
        assert self.headers["Project-Access-Token"] == "fixture"
        query = json.loads(self.rfile.read(int(self.headers["content-length"])))
        assert query["query"].strip().startswith("query Scope(")
        sid = query["variables"]["sid"]
        assert sid in (WEB, WORKER) and query["variables"]["eid"] == ENV
        name = "web" if sid == WEB else "worker"
        domains = [
            {"domain": host, "id": ident, "serviceId": sid, "environmentId": ENV,
             "projectId": PROJECT, "targetPort": 8080, "status": {"verified": True}}
            for host, ident in BINDING["services"][name]["domains"].items()
        ]
        body = json.dumps({"data": {
            "projectToken": {"id": TOKEN, "projectId": PROJECT, "environmentId": ENV},
            "serviceInstance": {"serviceId": sid, "environmentId": ENV,
                                "serviceName": name, "domains": {"customDomains": domains}},
        }}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def plan(root, folder, endpoint, env):
    source = REPO / root
    for path in [*source.glob("*.tf"), source / ".terraform.lock.hcl"]:
        text = path.read_text().replace('backend "s3"', 'backend "local"')
        text = text.replace("https://backboard.railway.app/graphql/v2", endpoint)
        text = text.replace('provider "github" { owner = split("/", var.repository)[0] }',
                            'provider "github" {\n  owner = split("/", var.repository)[0]\n'
                            f'  base_url = "{endpoint}/"\n  token = "fixture"\n}}')
        assert "https://" not in text and 'backend "s3"' not in text
        if 'provider "github"' in text:
            assert endpoint in text
        (folder / path.name).write_text(text)

    def tofu(*args):
        return subprocess.check_output(["tofu", *args], cwd=folder, env=env)

    tofu("init", "-input=false", "-lockfile=readonly",
         "-plugin-dir=" + str(source / ".terraform/providers"))
    tofu("plan", "-parallelism=1", "-input=false", "-out=test.tfplan")
    assert json.loads((folder / "test.tfplan").read_text())["encrypted_data"]
    return json.loads(tofu("show", "-json", "test.tfplan"))


def test(root, endpoint):
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        env = dict(PATH=os.environ["PATH"], HOME=tmp, TF_VAR_repository="owner/app",
                   TF_VAR_credential=json.dumps(BINDING))
        if root == "release":
            env.update(TF_VAR_image_owner="example", TF_VAR_image_tag="a" * 40,
                       TF_VAR_state_passphrase="test-only-deployment-encryption-key")
            (folder / "app.auto.tfvars.json").write_text(json.dumps({"manifest": MANIFEST}))
            flag, value, gate = "manifest", MANIFEST, "scripts/review-release.jq"
        else:
            env.update(TF_VAR_operator_key="test-only-credential-delivery-key")
            flag, value, gate = "inventory", {"total_count": 0, "secrets": []}, "bootstrap/access/review.jq"
        original = plan(root, folder, endpoint, env)

        def check(expr, allowed=False, data=value):
            candidate = subprocess.check_output(["jq", "-c", expr], input=json.dumps(original).encode())
            result = subprocess.run(["jq", "-e", "--argjson", flag, json.dumps([data]),
                                     "-f", str(REPO / gate)], env=env, input=candidate, capture_output=True)
            assert result.returncode in (0, 1), (expr, result.stderr)
            assert (result.returncode == 0) == allowed, (root, expr)
            if root == "release" and allowed:
                subprocess.run(["jq", "-e", "-f", str(REPO / "scripts/review-plan.jq")],
                               input=candidate, check=True, stdout=subprocess.DEVNULL)

        check(".", True)
        for expr in (
            '.resource_changes += [.resource_changes[0]]', '.resource_changes = []',
            '.checks = []', '.checks[0].status = "unknown"', '.errored = true',
            '.variables.repository.value = "other/app"', '.variables.credential.value.token = "other"',
            '.resource_changes[0].change.actions = ["delete"]',
            '.resource_changes[0].change.importing = {id:"existing"}',
            '.resource_drift = .resource_changes',
        ):
            check(expr)
        if root == "release":
            check('.resource_changes[0].change.actions = ["update"]', True)
            check('.resource_changes[1].change.actions = ["no-op"]', True)
            for expr in (
                '.resource_changes[0].change.after.mutation_variables.serviceId = "other"',
                '.resource_changes[1].change.after.read_query_variables.environmentId = "other"',
                '.resource_changes[0].change.after.mutation_variables.image = "other" | .planned_values.outputs.services.value.web.image = "other"',
                '.resource_changes[0].change.after.mutation_variables.extra = "other"',
                '.resource_changes[1].change.actions = ["read"]',
                '.planned_values.outputs.services.value.web.hostname = "other"',
                'del(.planned_values.outputs.services.value.worker.image)',
                'del(.resource_changes[1])',
            ):
                check(expr)
        else:
            check(".", data={"total_count": 1, "secrets": []})
            check(".", data={"total_count": 1, "secrets": [{"name": "railway_release"}]})
            check('.resource_changes[0].change.actions = ["update"]')
            check('.resource_changes[0].change.after.secret_name = "OTHER"')
            check('.resource_changes[0].change.after_sensitive.value = false')
            check('.resource_changes[0].change.after.value = "{}"')


if __name__ == "__main__":
    workflow = (REPO / ".github/workflows/deploy.yml").read_text()
    assert set(re.findall(r"secrets\.(\w+)", workflow)) == {
        "STATE_BUCKET", "STATE_ACCESS_KEY_ID", "STATE_SECRET_ACCESS_KEY", "STATE_PASSPHRASE",
        "CLOUDFLARE_ACCOUNT_ID", "DOCKER_USERNAME", "DOCKER_PASSWORD", "RAILWAY_RELEASE",
    }
    assert workflow.count("\n  deploy:\n") == 1 and "tofu -chdir=infra" not in workflow
    with HTTPServer(("127.0.0.1", 0), Fixture) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        for root in ("release", "bootstrap/access"):
            test(root, f"http://127.0.0.1:{server.server_port}")
        server.shutdown()
    print("Release and delivery plan tests passed.")
