import hashlib
import io
import lzma
import tarfile
import tempfile
import unittest
from pathlib import Path

import rootfs_audit


class RootfsAuditTest(unittest.TestCase):
    def make_archive(self, directory, entries):
        archive = Path(directory) / "rootfs.tar.xz"
        with tarfile.open(archive, "w:xz") as tf:
            for name, kind, value in entries:
                info = tarfile.TarInfo(name)
                if kind == "file":
                    data = value if isinstance(value, bytes) else value.encode()
                    info.size = len(data)
                    tf.addfile(info, io.BytesIO(data))
                elif kind == "symlink":
                    info.type = tarfile.SYMTYPE
                    info.linkname = value
                    tf.addfile(info)
            return archive

    def valid_entries(self):
        return [
            ("etc/os-release", "file", 'ID=debian\nVERSION_ID="13"\nVERSION_CODENAME=trixie\n'),
            ("var/lib/dpkg/status", "file", "Package: base-files\nArchitecture: arm64\n"),
            ("usr/bin/bash", "file", "bash binary marker"),
            ("usr/bin/apt-get", "file", "apt marker"),
            ("usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1", "file",
             b"\x7fELF\x02\x01\x01\x00" + bytes(8) + bytes(2) + (183).to_bytes(2, "little") + bytes(44)),
            ("bin", "symlink", "usr/bin"),
        ]

    def test_valid_debian_arm64_archive_and_internal_symlink(self):
        with tempfile.TemporaryDirectory() as directory:
            archive = self.make_archive(directory, self.valid_entries())
            expected = hashlib.sha256(archive.read_bytes()).hexdigest()
            result = rootfs_audit.audit(str(archive), expected)
            self.assertTrue(result["archive_checks_passed"])
            self.assertFalse(result["eligible_for_install"])
            self.assertFalse(result["publisher_authenticity_verified"])
            self.assertEqual(result["release"]["VERSION_CODENAME"], "trixie")
            self.assertIn("bin/bash", result["required_files_present"])

    def test_rejects_symlink_that_escapes_rootfs(self):
        entries = self.valid_entries() + [("etc/escape", "symlink", "../../outside")]
        with tempfile.TemporaryDirectory() as directory:
            archive = self.make_archive(directory, entries)
            expected = hashlib.sha256(archive.read_bytes()).hexdigest()
            result = rootfs_audit.audit(str(archive), expected)
            self.assertFalse(result["checks"]["archive_paths_safe"])
            self.assertFalse(result["archive_checks_passed"])

    def test_requires_independently_supplied_matching_digest(self):
        with tempfile.TemporaryDirectory() as directory:
            archive = self.make_archive(directory, self.valid_entries())
            result = rootfs_audit.audit(str(archive), "0" * 64)
            self.assertFalse(result["checks"]["sha256_matches_expected"])
            self.assertFalse(result["archive_checks_passed"])

    def test_rejects_duplicate_archive_paths(self):
        entries = self.valid_entries() + [("usr/bin/bash", "file", "second copy")]
        with tempfile.TemporaryDirectory() as directory:
            archive = self.make_archive(directory, entries)
            expected = hashlib.sha256(archive.read_bytes()).hexdigest()
            result = rootfs_audit.audit(str(archive), expected)
            self.assertFalse(result["checks"]["archive_paths_safe"])
            self.assertIn("usr/bin/bash", result["duplicate_paths"])

    def test_invalid_xz_returns_clear_cli_error(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "bad.tar.xz"
            path.write_bytes(b"not an xz archive")
            with self.assertRaises((tarfile.TarError, lzma.LZMAError, EOFError)):
                rootfs_audit.audit(str(path), hashlib.sha256(path.read_bytes()).hexdigest())


if __name__ == "__main__":
    unittest.main()
