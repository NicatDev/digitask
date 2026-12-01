"""
API giriş və icazə testləri.
İşə salmaq:  python manage.py test users.test_security --settings=core.settings_test
"""
import re

from django.test import TestCase
from django.urls import URLPattern, URLResolver, get_resolver
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import AccessToken

from users.models import Group, Region, Role, User

# Bilərəkdən girişsiz açıq olan ünvanlar
PUBLIC_PREFIXES = ("api/token", "api/schema", "api/app/download", "admin/", "media/", "static/")


def _all_api_paths(patterns=None, prefix=""):
    patterns = get_resolver().url_patterns if patterns is None else patterns
    for p in patterns:
        route = prefix + str(p.pattern).lstrip("^").rstrip("$")
        if isinstance(p, URLResolver):
            yield from _all_api_paths(p.url_patterns, route)
        elif isinstance(p, URLPattern):
            if "format" in route:
                continue
            path = re.sub(r"\(\?P<[^>]+>[^)]*\)|<[^>]+>", "1", route).replace("\\", "").replace("?", "")
            yield path


def _client(user=None):
    c = APIClient()
    if user:
        c.credentials(HTTP_AUTHORIZATION=f"Bearer {AccessToken.for_user(user)}")
    return c


class ApiSecurityTests(TestCase):
    def setUp(self):
        self.admin_role = Role.objects.create(name="Admin", is_admin=True)
        self.plain_role = Role.objects.create(name="Texnik", is_task_reader=True)
        self.region = Region.objects.create(name="R")
        self.group = Group.objects.create(region=self.region, name="G")
        self.admin = User.objects.create_user("admin", password="Admin-pass-1", role=self.admin_role)
        self.plain = User.objects.create_user("plain", password="Plain-pass-1", role=self.plain_role)

    # --- girişsiz ---
    def test_no_endpoint_is_open_to_anonymous(self):
        c = _client()
        open_paths = []
        for path in sorted(set(_all_api_paths())):
            if path.startswith(PUBLIC_PREFIXES) or not path.startswith("api/"):
                continue
            for method in ("get", "post"):
                code = getattr(c, method)("/" + path).status_code
                if code not in (401, 403, 404, 405):
                    open_paths.append((method.upper(), path, code))
        self.assertEqual(open_paths, [], "Girişsiz açıq ünvanlar: %s" % open_paths)

    def test_anonymous_cannot_change_passwords_or_create_users(self):
        c = _client()
        r = c.post(f"/api/users/{self.admin.id}/change_password/", {"password": "Hack-pass-1"}, format="json")
        self.assertEqual(r.status_code, 401)
        r = c.post("/api/users/", {"username": "x", "password": "Xx-123456", "role": self.admin_role.id}, format="json")
        self.assertEqual(r.status_code, 401)
        self.admin.refresh_from_db()
        self.assertTrue(self.admin.check_password("Admin-pass-1"))
        self.assertFalse(User.objects.filter(username="x").exists())

    def test_login_still_works(self):
        r = _client().post("/api/token/", {"username": "plain", "password": "Plain-pass-1"}, format="json")
        self.assertEqual(r.status_code, 200)
        self.assertIn("access", r.data)

    # --- adi istifadəçi ---
    def test_plain_user_can_read_lists_and_manage_self(self):
        c = _client(self.plain)
        for url in ("/api/users/", "/api/users/me/", "/api/roles/", "/api/regions/", "/api/groups/"):
            self.assertEqual(c.get(url).status_code, 200, url)
        self.assertEqual(c.patch("/api/users/me/", {"first_name": "Ad"}, format="json").status_code, 200)
        r = c.post("/api/users/me/change_password/", {"old_password": "Plain-pass-1", "new_password": "Plain-pass-2"}, format="json")
        self.assertEqual(r.status_code, 200)
        r = c.post("/api/users/register-fcm-token/", {"fcm_token": "abc", "platform": "ios"}, format="json")
        self.assertEqual(r.status_code, 200)
        r = c.post("/api/audit/logs/notification-errors/", {"message": "m", "platform": "ios"}, format="json")
        self.assertEqual(r.status_code, 201)

    def test_plain_user_cannot_escalate_or_manage_others(self):
        c = _client(self.plain)
        checks = [
            c.post(f"/api/users/{self.admin.id}/change_password/", {"password": "Hack-pass-1"}, format="json"),
            c.post("/api/users/", {"username": "x", "password": "Xx-123456"}, format="json"),
            c.patch(f"/api/users/{self.plain.id}/", {"role": self.admin_role.id}, format="json"),
            c.delete(f"/api/users/{self.admin.id}/"),
            c.post("/api/roles/", {"name": "Hack", "is_super_admin": True}, format="json"),
            c.patch(f"/api/roles/{self.plain_role.id}/", {"is_admin": True}, format="json"),
            c.post("/api/regions/", {"name": "Hack"}, format="json"),
            c.delete(f"/api/groups/{self.group.id}/"),
            c.patch("/api/users/me/", {"role": self.admin_role.id}, format="json"),
            c.patch("/api/users/me/", {"is_active": False}, format="json"),
            c.get("/api/audit/logs/"),
        ]
        self.assertEqual([r.status_code for r in checks], [403] * len(checks))
        self.plain.refresh_from_db()
        self.plain_role.refresh_from_db()
        self.assertEqual(self.plain.role_id, self.plain_role.id)
        self.assertFalse(self.plain_role.is_admin)
        self.assertTrue(self.plain.is_active)

    # --- administrator ---
    def test_admin_keeps_management_rights(self):
        c = _client(self.admin)
        r = c.post("/api/users/", {"username": "new", "password": "New-pass-123", "role": self.plain_role.id}, format="json")
        self.assertEqual(r.status_code, 201, r.content)
        r = c.post(f"/api/users/{self.plain.id}/change_password/", {"password": "Set-by-admin-1"}, format="json")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(c.post("/api/roles/", {"name": "Yeni"}, format="json").status_code, 201)
        self.assertEqual(c.post("/api/regions/", {"name": "Yeni"}, format="json").status_code, 201)
        self.assertEqual(c.get("/api/audit/logs/").status_code, 200)
        self.assertEqual(c.patch("/api/users/me/", {"group": self.group.id}, format="json").status_code, 200)
