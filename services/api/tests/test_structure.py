"""Keep the shared backend packages independent of the feature modules."""
import ast
import importlib
import pkgutil
import unittest
from pathlib import Path

import app


class PackageTests(unittest.TestCase):
    def test_all_modules_import_without_starting_services(self):
        for module in pkgutil.walk_packages(app.__path__, "app."):
            with self.subTest(module=module.name):
                importlib.import_module(module.name)

    def test_shared_layers_do_not_depend_on_business_features(self):
        root = Path(app.__file__).parent
        for layer in ("core", "infrastructure"):
            allowed = {"core", layer}
            for path in (root / layer).rglob("*.py"):
                module = ast.parse(path.read_text(encoding="utf-8"))
                for node in ast.walk(module):
                    if isinstance(node, ast.ImportFrom):
                        imports = [node.module or ""]
                    elif isinstance(node, ast.Import):
                        imports = [alias.name for alias in node.names]
                    else:
                        continue
                    for name in imports:
                        if name.startswith("app."):
                            self.assertIn(name.split(".")[1], allowed, f"{path}:{node.lineno} imports {name}")
