"""
Tapşırıq yarananda / tamamlananda Django staff və superuser-lər qrupdan asılı olmayaraq bildiriş alır.
Digər bildirişlər (status dəyişdi, icraçı əlavə olundu) əvvəlki kimi qalır.
İşə salmaq:  python manage.py test notifications.test_staff_task_notifications --settings=core.settings_test
"""
from django.test import TestCase
from rest_framework.test import APIClient
from rest_framework_simplejwt.tokens import AccessToken

from notifications.models import Notification
from tasks.models import Customer, Task
from users.models import Group, Region, Role, User
from users.task_permissions import build_role_description

ALL_STATUSES = [c[0] for c in Task.Status.choices]


def _ids(notification):
    return set(notification.target_users.values_list("pk", flat=True))


class StaffTaskNotificationTests(TestCase):
    def setUp(self):
        self.region = Region.objects.create(name="R")
        self.g1 = Group.objects.create(region=self.region, name="G1")
        self.g2 = Group.objects.create(region=self.region, name="G2")
        role = Role.objects.create(
            name="Texnik",
            description=build_role_description(
                "",
                task_permissions={"view_module": True, "create": True, "change_status": True},
                task_status_visibility={
                    "visible_statuses": ALL_STATUSES,
                    "status_scopes": {s: "all" for s in ALL_STATUSES},
                },
            ),
        )
        self.actor = User.objects.create_user("actor", password="x", role=role, group=self.g1)
        self.g1_member = User.objects.create_user("g1m", password="x", role=role, group=self.g1)
        self.g2_member = User.objects.create_user("g2m", password="x", role=role, group=self.g2)
        self.staff_other = User.objects.create_user("staff", password="x", group=self.g2, is_staff=True)
        self.staff_nogroup = User.objects.create_user("staff0", password="x", is_staff=True)
        self.superuser = User.objects.create_superuser("root", password="x")
        self.staff_inactive = User.objects.create_user("staffoff", password="x", is_staff=True, is_active=False)
        self.customer = Customer.objects.create(
            full_name="M", region=self.region, address_coordinates={"lat": 40.4, "lng": 49.8}
        )
        self.client = APIClient()
        self.client.credentials(HTTP_AUTHORIZATION=f"Bearer {AccessToken.for_user(self.actor)}")
        self.staff_ids = {self.staff_other.pk, self.staff_nogroup.pk, self.superuser.pk}

    def _create(self, group):
        data = {"customer": self.customer.pk, "title": "T"}
        if group is not None:
            data["group"] = group.pk
        r = self.client.post("/api/tasks/tasks/", data, format="json")
        self.assertEqual(r.status_code, 201, r.content)
        return Task.objects.get(pk=r.data["id"])

    def _last(self, ntype, task):
        return Notification.objects.filter(notification_type=ntype, related_task=task).latest("id")

    def test_created_goes_to_group_plus_all_staff(self):
        task = self._create(self.g1)
        n = self._last(Notification.NotificationType.TASK_CREATED, task)
        self.assertEqual(_ids(n), {self.actor.pk, self.g1_member.pk} | self.staff_ids)
        self.assertNotIn(self.g2_member.pk, _ids(n))
        self.assertNotIn(self.staff_inactive.pk, _ids(n))

    def test_created_without_group_goes_to_staff_only(self):
        task = self._create(None)
        n = self._last(Notification.NotificationType.TASK_CREATED, task)
        self.assertEqual(_ids(n), self.staff_ids)

    def test_done_goes_to_group_plus_all_staff(self):
        task = self._create(self.g1)
        r = self.client.patch(f"/api/tasks/tasks/{task.pk}/update_status/", {"status": "done"}, format="json")
        self.assertEqual(r.status_code, 200, r.content)
        n = self._last(Notification.NotificationType.TASK_COMPLETED, task)
        self.assertEqual(_ids(n), {self.actor.pk, self.g1_member.pk} | self.staff_ids)

    def test_done_without_group_goes_to_staff_only(self):
        task = self._create(None)
        r = self.client.patch(f"/api/tasks/tasks/{task.pk}/update_status/", {"status": "done"}, format="json")
        self.assertEqual(r.status_code, 200, r.content)
        n = self._last(Notification.NotificationType.TASK_COMPLETED, task)
        self.assertEqual(_ids(n), self.staff_ids)

    def test_other_status_change_unchanged(self):
        """Status dəyişikliyi əvvəlki kimi: yalnız qrupdakı adminlər — staff-a getmir."""
        task = self._create(self.g1)
        r = self.client.patch(f"/api/tasks/tasks/{task.pk}/update_status/", {"status": "in_progress"}, format="json")
        self.assertEqual(r.status_code, 200, r.content)
        self.assertFalse(
            Notification.objects.filter(
                notification_type=Notification.NotificationType.TASK_STATUS_CHANGED,
                target_users__in=self.staff_ids,
            ).exists()
        )
