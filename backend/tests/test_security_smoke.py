import base64
import importlib
import io
import os
import sys
import unittest
import warnings
from contextlib import contextmanager
from unittest import mock

from fastapi.testclient import TestClient
from PIL import Image

TEST_API_TOKEN = "unit-test-token-not-secret"


warnings.filterwarnings(
    "ignore",
    message=r"'asyncio\.iscoroutinefunction' is deprecated and slated for removal in Python 3\.16; use inspect\.iscoroutinefunction\(\) instead",
    category=DeprecationWarning,
)


@contextmanager
def app_env(**overrides):
    original = {key: os.environ.get(key) for key in overrides}
    try:
        for key, value in overrides.items():
            os.environ[key] = value
        yield
    finally:
        for key, value in original.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value


def purge_app_modules() -> None:
    for name in list(sys.modules):
        if name == "app" or name.startswith("app."):
            del sys.modules[name]


def load_test_client(**env_overrides) -> TestClient:
    base_env = {
        "ENVIRONMENT": "development",
        "DEV_MOCK_IDENTIFY": "false",
        "API_TOKEN": TEST_API_TOKEN,
        "MARIADB_PASSWORD": "x",
        "ANTHROPIC_API_KEY": "key",
    }
    base_env.update(env_overrides)
    purge_app_modules()
    with app_env(**base_env):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", DeprecationWarning)
            app = importlib.import_module("app.main").app
        return TestClient(app)


class SecuritySmokeTests(unittest.TestCase):
    def setUp(self):
        purge_app_modules()

    def _exhibit_payload(self, *, photos_base64=None):
        return {
            "name": "Commodore 64",
            "type": "Komputer",
            "vendor": "Commodore",
            "model": "C64",
            "serial_number": "ABC123",
            "part_number": "PN-1",
            "revision": "Assy 250466",
            "production_year": 1984,
            "status": "Niesprawdzony",
            "storage_place": "Regał A",
            "description": "Testowy wpis",
            "value": 1000,
            "has_original_packaging": False,
            "photos_base64": photos_base64 or [],
        }

    def _jpeg_bytes(self, size=(32, 32), color=(0, 255, 0)):
        jpeg = io.BytesIO()
        Image.new("RGB", size, color).save(jpeg, format="JPEG")
        return jpeg.getvalue()

    def test_missing_bearer_token_returns_401_with_challenge(self):
        client = load_test_client()

        response = client.get("/api/v1/dictionaries/types")

        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json()["detail"], "Missing Bearer token")
        self.assertEqual(response.headers.get("www-authenticate"), "Bearer")
        self.assertEqual(response.headers.get("x-content-type-options"), "nosniff")
        self.assertEqual(response.headers.get("x-frame-options"), "DENY")

    def test_security_headers_are_present_on_error_responses(self):
        client = load_test_client(DEV_MOCK_IDENTIFY="true")
        app = importlib.import_module("app.main").app
        app.state.limiter._storage.reset()

        response_404 = client.get("/definitely-missing")

        for _ in range(10):
            response = client.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
            )
            self.assertEqual(response.status_code, 200)

        response_429 = client.post(
            "/api/v1/identify",
            headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
        )

        client_500 = load_test_client()
        identify_api = importlib.import_module("app.api.identify")
        with mock.patch.object(identify_api, "identify", side_effect=RuntimeError("config broke")):
            response_500 = client_500.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
            )

        self.assertEqual(response_404.status_code, 404)
        self.assertEqual(response_429.status_code, 429)
        self.assertEqual(response_500.status_code, 500)

        for response in (response_404, response_429, response_500):
            self.assertEqual(response.headers.get("x-content-type-options"), "nosniff")
            self.assertEqual(response.headers.get("x-frame-options"), "DENY")

    def test_production_disables_docs_and_health_is_minimal(self):
        client = load_test_client(
            ENVIRONMENT="production",
            DEV_MOCK_IDENTIFY="false",
        )

        health = client.get("/health")
        docs = client.get("/docs")
        redoc = client.get("/redoc")
        openapi = client.get("/openapi.json")

        self.assertEqual(health.status_code, 200)
        self.assertEqual(health.json(), {"status": "ok", "version": "0.0.6"})
        self.assertEqual(docs.status_code, 404)
        self.assertEqual(redoc.status_code, 404)
        self.assertEqual(openapi.status_code, 404)

    def test_production_blocks_dev_mock_on_startup(self):
        purge_app_modules()
        with app_env(
            ENVIRONMENT="production",
            DEV_MOCK_IDENTIFY="true",
            API_TOKEN=TEST_API_TOKEN,
            MARIADB_PASSWORD="x",
            ANTHROPIC_API_KEY="key",
        ):
            with warnings.catch_warnings():
                warnings.simplefilter("ignore", DeprecationWarning)
                with self.assertRaises(RuntimeError):
                    importlib.import_module("app.main")

    def test_similar_unavailable_returns_503_without_internal_details(self):
        client = load_test_client()
        similarity = importlib.import_module("app.similarity")
        similarity._IMPORT_ERROR = "SECRET-DETAIL-SHOULD-NOT-LEAK"

        image = io.BytesIO()
        Image.new("RGB", (16, 16), (255, 0, 0)).save(image, format="JPEG")
        response = client.post(
            "/api/v1/similar",
            headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            files={"image": ("probe.jpg", image.getvalue(), "image/jpeg")},
        )

        self.assertEqual(response.status_code, 503)
        self.assertEqual(
            response.json(),
            {"detail": "Similarity search chwilowo niedostępny"},
        )
        self.assertNotIn("SECRET-DETAIL-SHOULD-NOT-LEAK", response.text)

    def test_image_validation_rejects_svg_and_accepts_jpeg(self):
        image_utils = importlib.import_module("app.image_utils")
        HTTPException = importlib.import_module("fastapi").HTTPException

        with self.assertRaises(HTTPException) as svg_error:
            image_utils.validate_image_bytes(b"<svg onload=alert(1)></svg>", "probe")
        self.assertEqual(svg_error.exception.status_code, 400)

        jpeg = io.BytesIO()
        Image.new("RGB", (32, 32), (0, 255, 0)).save(jpeg, format="JPEG")
        image_utils.validate_image_bytes(jpeg.getvalue(), "probe")

    def test_exhibits_rejects_invalid_base64_photo(self):
        client = load_test_client()

        response = client.post(
            "/api/v1/exhibits",
            headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            json=self._exhibit_payload(photos_base64=["%%%not-base64%%%"]),
        )

        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json()["detail"], "Zdjęcie #0: niepoprawny base64")

    def test_exhibits_rejects_oversized_photo_after_base64_decode(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        with mock.patch.object(exhibits, "MAX_PHOTO_BYTES", 4):
            response = client.post(
                "/api/v1/exhibits",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                json=self._exhibit_payload(photos_base64=["QUJDREVG"]),  # "ABCDEF" => 6 bytes
            )

        self.assertEqual(response.status_code, 413)
        self.assertEqual(response.json()["detail"], "Zdjęcie #0 przekracza 0 MB")

    def test_exhibits_success_path_writes_exhibit_and_photo(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def __init__(self):
                self.calls = []

            def execute(self, sql, params=None):
                self.calls.append((sql, params))

        fake_cursor = FakeCursor()

        @contextmanager
        def fake_db_cursor():
            yield fake_cursor

        lookup_ids = iter(["type-id", "vendor-id", "model-id", "status-id", "storage-id"])

        with (
            mock.patch.object(exhibits, "db_cursor", fake_db_cursor),
            mock.patch.object(exhibits, "lookup_or_insert", side_effect=lambda *args, **kwargs: next(lookup_ids)),
            mock.patch.object(exhibits, "validate_image_bytes"),
            mock.patch.object(exhibits, "preprocess_for_storage", return_value=b"processed-jpeg"),
            mock.patch.object(exhibits.uuid, "uuid4", side_effect=["exhibit-uuid", "photo-uuid-1"]),
        ):
            response = client.post(
                "/api/v1/exhibits",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                json=self._exhibit_payload(photos_base64=["QUJDRA=="]),  # "ABCD"
            )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(
            response.json(),
            {"id": "exhibit-uuid", "photos_count": 1},
        )
        self.assertEqual(len(fake_cursor.calls), 2)
        self.assertIn("INSERT INTO eksponaty", fake_cursor.calls[0][0])
        self.assertEqual(fake_cursor.calls[0][1][0], "exhibit-uuid")
        self.assertEqual(fake_cursor.calls[0][1][1], "Commodore 64")
        self.assertIn("INSERT INTO photos", fake_cursor.calls[1][0])
        self.assertEqual(fake_cursor.calls[1][1], ("photo-uuid-1", "exhibit-uuid", b"processed-jpeg"))

    def test_exhibits_multipart_success_path_persists_streamed_photo(self):
        """C-D02: multipart wariant zapisu — Form fields + UploadFile zamiast JSON+base64."""
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def __init__(self):
                self.calls = []

            def execute(self, sql, params=None):
                self.calls.append((sql, params))

        fake_cursor = FakeCursor()

        @contextmanager
        def fake_db_cursor():
            yield fake_cursor

        lookup_ids = iter(["type-id", "vendor-id", "model-id", "status-id", "storage-id"])
        meta_fields = {
            "name": "Commodore 64",
            "type": "Komputer",
            "vendor": "Commodore",
            "model": "C64",
            "status": "Niesprawdzony",
            "storage_place": "Regał A",
            "production_year": "1984",
            "has_original_packaging": "false",
        }
        photo_bytes = self._jpeg_bytes(size=(16, 16))

        with (
            mock.patch.object(exhibits, "db_cursor", fake_db_cursor),
            mock.patch.object(exhibits, "lookup_or_insert", side_effect=lambda *args, **kwargs: next(lookup_ids)),
            mock.patch.object(exhibits, "validate_image_bytes"),
            mock.patch.object(exhibits, "preprocess_for_storage", return_value=b"processed-multipart-jpeg"),
            mock.patch.object(exhibits.uuid, "uuid4", side_effect=["multi-exhibit-uuid", "multi-photo-uuid-1"]),
        ):
            response = client.post(
                "/api/v1/exhibits/multipart",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                data=meta_fields,
                files={"photos": ("test.jpg", photo_bytes, "image/jpeg")},
            )

        self.assertEqual(response.status_code, 201)
        self.assertEqual(response.json(), {"id": "multi-exhibit-uuid", "photos_count": 1})
        self.assertEqual(len(fake_cursor.calls), 2)
        self.assertIn("INSERT INTO eksponaty", fake_cursor.calls[0][0])
        self.assertEqual(fake_cursor.calls[0][1][0], "multi-exhibit-uuid")
        self.assertIn("INSERT INTO photos", fake_cursor.calls[1][0])
        self.assertEqual(fake_cursor.calls[1][1], ("multi-photo-uuid-1", "multi-exhibit-uuid", b"processed-multipart-jpeg"))

    def test_exhibits_multipart_rejects_oversized_photo(self):
        """C-D02: multipart endpoint też respektuje MAX_PHOTO_BYTES."""
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")
        meta_fields = {
            "name": "X", "type": "Komputer", "vendor": "V", "model": "M",
            "status": "Niesprawdzony", "storage_place": "S",
        }
        with mock.patch.object(exhibits, "MAX_PHOTO_BYTES", 4):
            response = client.post(
                "/api/v1/exhibits/multipart",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                data=meta_fields,
                files={"photos": ("big.jpg", b"ABCDEFGH", "image/jpeg")},  # 8 bytes > 4
            )
        self.assertEqual(response.status_code, 413)

    def test_get_exhibit_returns_404_when_record_missing(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def execute(self, sql, params=None):
                self.last_query = (sql, params)

            def fetchone(self):
                return None

        fake_cursor = FakeCursor()

        @contextmanager
        def fake_db_cursor():
            yield fake_cursor

        with mock.patch.object(exhibits, "db_cursor", fake_db_cursor):
            response = client.get(
                "/api/v1/exhibits/missing-id",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response.status_code, 404)
        self.assertEqual(response.json()["detail"], "Nie znaleziono eksponatu")

    def test_get_exhibit_returns_detail_with_photo_preview(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def __init__(self):
                self.execute_calls = 0

            def execute(self, sql, params=None):
                self.execute_calls += 1

            def fetchone(self):
                return {
                    "id": "exhibit-1",
                    "name": "Commodore 64",
                    "type": "Komputer",
                    "vendor": "Commodore",
                    "model": "C64",
                    "serial_number": "ABC123",
                    "part_number": "PN-1",
                    "revision": "Assy 250466",
                    "production_year": 1984,
                    "status": "Niesprawdzony",
                    "storage_place": "Regał A",
                    "description": "Testowy wpis",
                    "has_original_packaging": 1,
                }

            def fetchall(self):
                return [{"photo": b"raw-photo-1"}, {"photo": b"raw-photo-2"}]

        fake_cursor = FakeCursor()

        @contextmanager
        def fake_db_cursor():
            yield fake_cursor

        with (
            mock.patch.object(exhibits, "db_cursor", fake_db_cursor),
            mock.patch.object(exhibits, "make_detail_image", return_value=b"detail-jpeg"),
        ):
            response = client.get(
                "/api/v1/exhibits/exhibit-1",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {
                "id": "exhibit-1",
                "name": "Commodore 64",
                "type": "Komputer",
                "vendor": "Commodore",
                "model": "C64",
                "serial_number": "ABC123",
                "part_number": "PN-1",
                "revision": "Assy 250466",
                "production_year": 1984,
                "status": "Niesprawdzony",
                "storage_place": "Regał A",
                "description": "Testowy wpis",
                "has_original_packaging": True,
                "photo_b64": "ZGV0YWlsLWpwZWc=",
                "photos_count": 2,
            },
        )

    def test_get_exhibit_keeps_response_when_preview_generation_fails(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def execute(self, sql, params=None):
                self.last_query = (sql, params)

            def fetchone(self):
                return {
                    "id": "exhibit-2",
                    "name": "Atari 800XL",
                    "type": "Komputer",
                    "vendor": "Atari",
                    "model": "800XL",
                    "serial_number": None,
                    "part_number": None,
                    "revision": None,
                    "production_year": 1983,
                    "status": "Niesprawdzony",
                    "storage_place": "Regał B",
                    "description": "Drugi wpis",
                    "has_original_packaging": 0,
                }

            def fetchall(self):
                return [{"photo": b"broken-photo"}]

        fake_cursor = FakeCursor()

        @contextmanager
        def fake_db_cursor():
            yield fake_cursor

        with (
            mock.patch.object(exhibits, "db_cursor", fake_db_cursor),
            mock.patch.object(exhibits, "make_detail_image", side_effect=RuntimeError("decode failed")),
        ):
            response = client.get(
                "/api/v1/exhibits/exhibit-2",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body["id"], "exhibit-2")
        self.assertIsNone(body["photo_b64"])
        self.assertEqual(body["photos_count"], 1)
        self.assertEqual(body["name"], "Atari 800XL")

    def test_default_rate_limit_returns_429_on_61st_request(self):
        client = load_test_client()
        app = importlib.import_module("app.main").app
        dictionaries = importlib.import_module("app.api.dictionaries")
        app.state.limiter._storage.reset()

        class FakeCursor:
            def execute(self, sql, params=None):
                self.last_query = (sql, params)

            def fetchall(self):
                return [{"id": "1", "name": "Komputer"}]

        @contextmanager
        def fake_db_cursor():
            yield FakeCursor()

        with mock.patch.object(dictionaries, "db_cursor", fake_db_cursor):
            for _ in range(60):
                response = client.get(
                    "/api/v1/dictionaries/types",
                    headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                )
                self.assertEqual(response.status_code, 200)

            response_61 = client.get(
                "/api/v1/dictionaries/types",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response_61.status_code, 429)

    def test_similar_custom_rate_limit_returns_429_on_31st_request(self):
        client = load_test_client()
        app = importlib.import_module("app.main").app
        similar = importlib.import_module("app.api.similar")
        app.state.limiter._storage.reset()

        image = io.BytesIO()
        Image.new("RGB", (16, 16), (255, 0, 0)).save(image, format="JPEG")
        file_payload = {"image": ("probe.jpg", image.getvalue(), "image/jpeg")}

        @contextmanager
        def fake_db_cursor():
            class FakeCursor:
                def execute(self, sql, params=None):
                    self.last_query = (sql, params)

                def fetchall(self):
                    return []

            yield FakeCursor()

        with (
            mock.patch.object(similar, "search_similar", return_value=[]),
            mock.patch.object(similar, "index_size", return_value=0),
            mock.patch.object(similar, "db_cursor", fake_db_cursor),
        ):
            for _ in range(30):
                response = client.post(
                    "/api/v1/similar",
                    headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                    files=file_payload,
                )
                self.assertEqual(response.status_code, 200)

            response_31 = client.post(
                "/api/v1/similar",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files=file_payload,
            )

        self.assertEqual(response_31.status_code, 429)

    def test_identify_rejects_more_than_five_images(self):
        client = load_test_client()
        image_bytes = self._jpeg_bytes()
        files = [
            ("images", (f"img{i}.jpg", image_bytes, "image/jpeg"))
            for i in range(6)
        ]

        response = client.post(
            "/api/v1/identify",
            headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            files=files,
        )

        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json()["detail"], "Wymagane 1-5 zdjęć, otrzymano 6")

    def test_identify_rejects_oversized_image(self):
        client = load_test_client()
        identify_api = importlib.import_module("app.api.identify")

        with mock.patch.object(identify_api, "MAX_IMAGE_BYTES", 4):
            response = client.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", b"ABCDEF", "image/jpeg")},
            )

        self.assertEqual(response.status_code, 413)
        self.assertEqual(response.json()["detail"], "Zdjęcie #1 przekracza 0 MB")

    def test_identify_rejects_invalid_image_payload(self):
        client = load_test_client()

        response = client.post(
            "/api/v1/identify",
            headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            files={"images": ("img.svg", b"<svg onload=alert(1)></svg>", "image/svg+xml")},
        )

        self.assertEqual(response.status_code, 400)
        self.assertIn("zdjęcie #1: niepoprawny obraz", response.json()["detail"])

    def test_identify_dev_mock_returns_mock_payload_without_real_api(self):
        client = load_test_client(DEV_MOCK_IDENTIFY="true")
        identify_api = importlib.import_module("app.api.identify")

        with mock.patch.object(identify_api, "identify", side_effect=AssertionError("real API should not be called")):
            response = client.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
            )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body["name"], "Klawiatura Amiga (mock)")
        self.assertEqual(body["type"], "Klawiatura")
        self.assertIn("MOCK", body["description"])

    def test_identify_rate_limit_returns_429_on_11th_request(self):
        client = load_test_client(DEV_MOCK_IDENTIFY="true")
        app = importlib.import_module("app.main").app
        app.state.limiter._storage.reset()

        for _ in range(10):
            response = client.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
            )
            self.assertEqual(response.status_code, 200)

        response_11 = client.post(
            "/api/v1/identify",
            headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
        )

        self.assertEqual(response_11.status_code, 429)

    def test_identify_runtime_error_returns_500_with_generic_message(self):
        client = load_test_client()
        identify_api = importlib.import_module("app.api.identify")

        with mock.patch.object(identify_api, "identify", side_effect=RuntimeError("missing ANTHROPIC_API_KEY")):
            response = client.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
            )

        self.assertEqual(response.status_code, 500)
        self.assertEqual(response.json()["detail"], "Błąd konfiguracji serwera")
        self.assertNotIn("ANTHROPIC_API_KEY", response.text)

    def test_identify_upstream_failure_returns_502_with_generic_message(self):
        client = load_test_client()
        identify_api = importlib.import_module("app.api.identify")

        with mock.patch.object(identify_api, "identify", side_effect=Exception("upstream exploded with payload details")):
            response = client.post(
                "/api/v1/identify",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
                files={"images": ("img.jpg", self._jpeg_bytes(), "image/jpeg")},
            )

        self.assertEqual(response.status_code, 502)
        self.assertEqual(response.json()["detail"], "Claude API niedostępne")
        self.assertNotIn("payload details", response.text)


    def test_list_exhibits_returns_empty_payload_when_table_is_empty(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def __init__(self):
                self._next = "count"

            def execute(self, sql, params=None):
                if "COUNT(*)" in sql:
                    self._next = "count"
                else:
                    self._next = "rows"

            def fetchone(self):
                return {"c": 0}

            def fetchall(self):
                return []

        @contextmanager
        def fake_db_cursor():
            yield FakeCursor()

        with mock.patch.object(exhibits, "db_cursor", fake_db_cursor):
            response = client.get(
                "/api/v1/exhibits",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(
            response.json(),
            {
                "results": [],
                "total": 0,
                "page": 1,
                "per_page": 50,
                "has_more": False,
            },
        )

    def test_list_exhibits_returns_items_with_thumbnails(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        list_rows = [
            {"id": "id-1", "name": "Atari 800XL", "vendor": "Atari", "model": "800XL"},
            {"id": "id-2", "name": "Commodore 64", "vendor": "Commodore", "model": "C64"},
        ]
        photo_rows = [
            {"eksponat_id": "id-1", "photo": b"raw-1"},
            {"eksponat_id": "id-2", "photo": b"raw-2"},
        ]

        class FakeCursor:
            def __init__(self):
                self.calls = 0

            def execute(self, sql, params=None):
                self.calls += 1
                self._mode = (
                    "count" if "COUNT(*)" in sql
                    else "list" if "ORDER BY" in sql
                    else "thumbs"
                )

            def fetchone(self):
                return {"c": 2}

            def fetchall(self):
                return list_rows if self._mode == "list" else photo_rows

        @contextmanager
        def fake_db_cursor():
            yield FakeCursor()

        with (
            mock.patch.object(exhibits, "db_cursor", fake_db_cursor),
            mock.patch.object(exhibits, "make_thumbnail", side_effect=lambda raw: b"thumb-" + raw),
        ):
            response = client.get(
                "/api/v1/exhibits?page=1&per_page=50",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body["total"], 2)
        self.assertEqual(body["page"], 1)
        self.assertEqual(body["per_page"], 50)
        self.assertFalse(body["has_more"])
        self.assertEqual(len(body["results"]), 2)
        self.assertEqual(body["results"][0]["name"], "Atari 800XL")
        self.assertEqual(body["results"][0]["vendor"], "Atari")
        self.assertEqual(
            body["results"][0]["thumbnail_b64"],
            base64.standard_b64encode(b"thumb-raw-1").decode("ascii"),
        )

    def test_list_exhibits_reports_has_more_when_more_pages_exist(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def execute(self, sql, params=None):
                self._mode = (
                    "count" if "COUNT(*)" in sql
                    else "list" if "ORDER BY" in sql
                    else "thumbs"
                )

            def fetchone(self):
                return {"c": 150}

            def fetchall(self):
                if self._mode == "list":
                    return [{"id": f"id-{i}", "name": f"Item {i}", "vendor": None, "model": None} for i in range(50)]
                return []

        @contextmanager
        def fake_db_cursor():
            yield FakeCursor()

        with mock.patch.object(exhibits, "db_cursor", fake_db_cursor):
            response = client.get(
                "/api/v1/exhibits?page=2&per_page=50",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )

        self.assertEqual(response.status_code, 200)
        body = response.json()
        self.assertEqual(body["total"], 150)
        self.assertEqual(body["page"], 2)
        self.assertTrue(body["has_more"])
        self.assertEqual(len(body["results"]), 50)
        self.assertIsNone(body["results"][0]["thumbnail_b64"])  # brak photos = None

    def test_list_exhibits_rejects_invalid_pagination(self):
        client = load_test_client()

        for bad in ("page=0", "per_page=0", "per_page=101"):
            response = client.get(
                f"/api/v1/exhibits?{bad}",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )
            self.assertEqual(response.status_code, 400, msg=bad)

    # --- wyszukiwanie / filtry / sortowanie (ZADANIA-wyszukiwanie.md) ---

    def _capture_list_queries(self, query_string):
        """Woła GET /exhibits z fałszywym kursorem; zwraca (response, [(sql, params), ...])."""
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")
        calls = []

        class FakeCursor:
            def execute(self, sql, params=None):
                calls.append((sql, list(params) if params is not None else None))

            def fetchone(self):
                return {"c": 0}

            def fetchall(self):
                return []

        @contextmanager
        def fake_db_cursor():
            yield FakeCursor()

        with mock.patch.object(exhibits, "db_cursor", fake_db_cursor):
            response = client.get(
                f"/api/v1/exhibits?{query_string}",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )
        return response, calls

    def test_list_exhibits_without_filters_keeps_old_behaviour(self):
        response, calls = self._capture_list_queries("page=1&per_page=50")
        self.assertEqual(response.status_code, 200)
        count_sql, count_params = calls[0]
        list_sql, list_params = calls[1]
        self.assertIn("COUNT(*)", count_sql)
        self.assertNotIn("LIKE", count_sql)
        self.assertEqual(count_params, [])
        self.assertIn("ORDER BY e.name ASC, e.name ASC, e.id ASC", list_sql)
        self.assertEqual(list_params, [50, 0])

    def test_list_exhibits_phrase_filters_count_and_list(self):
        response, calls = self._capture_list_queries("q=%20commodore%20")
        self.assertEqual(response.status_code, 200)
        for sql, params in calls[:2]:
            self.assertIn("e.serial_number LIKE %s", sql)
            self.assertIn("v.name LIKE %s", sql)
            self.assertIn("m.name LIKE %s", sql)
            self.assertEqual(params[:6], ["%commodore%"] * 6)  # spacje obcięte

    def test_list_exhibits_phrase_wildcards_are_literal(self):
        response, calls = self._capture_list_queries("q=50%25_off")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(calls[0][1][0], "%50\\%\\_off%")

    def test_list_exhibits_blank_phrase_is_no_filter(self):
        response, calls = self._capture_list_queries("q=%20%20%20")
        self.assertEqual(response.status_code, 200)
        self.assertNotIn("LIKE", calls[0][0])
        self.assertEqual(calls[0][1], [])

    def test_list_exhibits_dictionary_filters_and_photos_combine(self):
        response, calls = self._capture_list_queries(
            "type_id=t1&vendor_id=v1&status_id=s1&storage_place_id=p1&has_photos=false&q=c64"
        )
        self.assertEqual(response.status_code, 200)
        sql, params = calls[0]
        for frag in ("e.type_id = %s", "e.vendor_id = %s", "e.status_id = %s",
                     "e.storage_place_id = %s", "NOT EXISTS (SELECT 1 FROM photos"):
            self.assertIn(frag, sql)
        self.assertEqual(params, ["%c64%"] * 6 + ["t1", "v1", "s1", "p1"])

    def test_list_exhibits_has_photos_true(self):
        _, calls = self._capture_list_queries("has_photos=true")
        self.assertIn("AND EXISTS (SELECT 1 FROM photos", calls[0][0])

    def test_list_exhibits_sort_and_order_from_whitelist(self):
        response, calls = self._capture_list_queries("sort=year&order=desc")
        self.assertEqual(response.status_code, 200)
        self.assertIn("ORDER BY e.production_year DESC, e.name ASC", calls[1][0])

    def test_list_exhibits_rejects_bad_sort_order_and_long_phrase(self):
        for bad in ("sort=e.id;DROP", "sort=price", "order=sideways", "q=" + "x" * 101):
            response, calls = self._capture_list_queries(bad)
            self.assertEqual(response.status_code, 422, msg=bad)
            self.assertEqual(calls, [], msg=bad)  # nic nie poszło do bazy

    def test_list_exhibits_total_counts_filtered_rows(self):
        client = load_test_client()
        exhibits = importlib.import_module("app.api.exhibits")

        class FakeCursor:
            def execute(self, sql, params=None):
                self._mode = "count" if "COUNT(*)" in sql else "list" if "ORDER BY" in sql else "thumbs"

            def fetchone(self):
                return {"c": 3}

            def fetchall(self):
                if self._mode == "list":
                    return [{"id": f"id-{i}", "name": f"C64 {i}", "vendor": "Commodore", "model": None} for i in range(3)]
                return []

        @contextmanager
        def fake_db_cursor():
            yield FakeCursor()

        with mock.patch.object(exhibits, "db_cursor", fake_db_cursor):
            response = client.get(
                "/api/v1/exhibits?q=c64",
                headers={"Authorization": f"Bearer {TEST_API_TOKEN}"},
            )
        body = response.json()
        self.assertEqual(body["total"], 3)
        self.assertFalse(body["has_more"])
        self.assertEqual(len(body["results"]), 3)


if __name__ == "__main__":
    unittest.main()
