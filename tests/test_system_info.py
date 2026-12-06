import sys
import tempfile
import unittest
from pathlib import Path

REPOSITORY = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPOSITORY / "scripts/system"))

import system_info  # noqa: E402


class SystemInfoTests(unittest.TestCase):
    def test_dmi_combines_or_deduplicates_vendor_and_filters_placeholders(self):
        with tempfile.TemporaryDirectory(prefix="dmi-") as tmp:
            dmi = Path(tmp)
            (dmi / "sys_vendor").write_text("HP\n")
            (dmi / "product_name").write_text("Victus by HP Gaming Laptop 15-fa2xxx\n")
            (dmi / "board_name").write_text("8DCD\n")
            (dmi / "bios_version").write_text("F.07\n")
            (dmi / "bios_date").write_text("03/04/2026\n")
            data = system_info.collect_dmi(str(dmi))
            self.assertEqual(data["deviceDisplayName"], "Victus by HP Gaming Laptop 15-fa2xxx")
            self.assertEqual(data["boardName"], "8DCD")
            self.assertEqual(data["biosVersion"], "F.07")

            (dmi / "sys_vendor").write_text("Lenovo\n")
            (dmi / "product_name").write_text("ThinkPad T14 Gen 4\n")
            data = system_info.collect_dmi(str(dmi))
            self.assertEqual(data["deviceDisplayName"], "Lenovo ThinkPad T14 Gen 4")

            (dmi / "sys_vendor").write_text("System manufacturer\n")
            (dmi / "product_name").write_text("To be filled by O.E.M.\n")
            (dmi / "board_name").write_text("Default string\n")
            data = system_info.collect_dmi(str(dmi))
            self.assertEqual(data["deviceDisplayName"], "")
            self.assertEqual(data["boardName"], "")

    def test_hybrid_intel_nvidia_gpus_via_lspci_and_drm(self):
        lspci_text = """0000:00:02.0 VGA compatible controller [0300]: Intel Corporation Raptor Lake-P [UHD Graphics] [8086:a7a8] (rev 04)
\tDeviceName:  Onboard IGD
\tSubsystem: Hewlett-Packard Company Device [103c:8dcd]
\tKernel driver in use: i915
0000:01:00.0 VGA compatible controller [0300]: NVIDIA Corporation GA107BM / GN20-P0-R-K2 [GeForce RTX 3050 6GB Laptop GPU] [10de:25ac] (rev a1)
\tDeviceName: NVIDIA Graphics Device
\tSubsystem: Hewlett-Packard Company Device [103c:8dcd]
\tKernel driver in use: nvidia
"""
        drm_cards = {
            "0000:01:00.0": {"bootVga": False, "driver": "nvidia", "vram": "", "vendorHex": "0x10de"},
            "0000:00:02.0": {"bootVga": True, "driver": "i915", "vram": "", "vendorHex": "0x8086"},
        }
        gpus = system_info.parse_gpus(lspci_text, drm_cards=drm_cards)
        self.assertEqual(len(gpus), 2)
        self.assertEqual(gpus[0]["role"], "Integrated")
        self.assertEqual(gpus[0]["name"], "Intel UHD Graphics (Raptor Lake-P)")
        self.assertEqual(gpus[0]["driver"], "i915")
        self.assertTrue(gpus[0]["primary"])

        self.assertEqual(gpus[1]["role"], "Discrete")
        self.assertEqual(gpus[1]["name"], "NVIDIA GeForce RTX 3050 6GB Laptop GPU")
        self.assertEqual(gpus[1]["driver"], "nvidia")
        self.assertFalse(gpus[1]["primary"])

    def test_hybrid_gpus_from_drm_and_pci_ids_without_lspci(self):
        with tempfile.TemporaryDirectory(prefix="drm-pci-") as tmp:
            pci_ids = Path(tmp) / "pci.ids"
            pci_ids.write_text(
                "1002  Advanced Micro Devices, Inc. [AMD/ATI]\n"
                "\t164e  Raphael [Radeon Graphics]\n"
                "10de  NVIDIA Corporation\n"
                "\t2684  AD102 [GeForce RTX 4090]\n"
            )
            drm = Path(tmp) / "drm"
            for card, slot, boot, vendor, dev, driver, vram in [
                ("card0", "0000:01:00.0", "0", "0x10de", "0x2684", "nvidia", ""),
                ("card1", "0000:0e:00.0", "1", "0x1002", "0x164e", "amdgpu", str(512 * 1024 * 1024)),
            ]:
                pci_dev = Path(tmp) / "devices" / slot
                pci_dev.mkdir(parents=True)
                (pci_dev / "boot_vga").write_text(boot)
                (pci_dev / "vendor").write_text(vendor)
                (pci_dev / "device").write_text(dev)
                (pci_dev / "uevent").write_text(
                    f"DRIVER={driver}\nPCI_CLASS=30000\nPCI_ID={vendor[2:].upper()}:{dev[2:].upper()}\n"
                )
                if vram:
                    (pci_dev / "mem_info_vram_total").write_text(vram)
                card_dir = drm / card
                card_dir.mkdir(parents=True)
                (card_dir / "device").symlink_to(pci_dev)

            cards = system_info.collect_drm_cards(str(drm), pci_ids_paths=[str(pci_ids)])
            gpus = system_info.parse_gpus("", drm_cards=cards)
            self.assertEqual(len(gpus), 2)
            self.assertEqual(gpus[0]["role"], "Integrated")
            self.assertEqual(gpus[0]["name"], "AMD Radeon Graphics")
            self.assertEqual(gpus[0]["driver"], "amdgpu")
            self.assertEqual(gpus[0]["vram"], "512 MiB")
            self.assertEqual(gpus[1]["role"], "Discrete")
            self.assertEqual(gpus[1]["name"], "NVIDIA GeForce RTX 4090")
            self.assertEqual(gpus[1]["driver"], "nvidia")

    def test_single_gpu_has_empty_role(self):
        lspci_text = """0000:03:00.0 VGA compatible controller [0300]: Advanced Micro Devices, Inc. [AMD/ATI] Navi 31 [Radeon RX 7900 XT] [1002:744c] (rev c8)
\tKernel driver in use: amdgpu
"""
        gpus = system_info.parse_gpus(lspci_text)
        self.assertEqual(len(gpus), 1)
        self.assertEqual(gpus[0]["name"], "AMD Radeon RX 7900 XT")
        self.assertEqual(gpus[0]["driver"], "amdgpu")
        self.assertEqual(gpus[0]["role"], "")

    def test_cpu_memory_and_storage_formatting(self):
        cpuinfo = "processor\t: 0\nmodel name\t: 13th Gen Intel(R) Core(TM) i5-13420H\n"
        lscpu = (
            "CPU(s):                          12\n"
            "Core(s) per socket:              8\n"
            "Socket(s):                       1\n"
            "CPU max MHz:                     4600.0000\n"
        )
        cpu = system_info.parse_cpu(cpuinfo, lscpu)
        self.assertEqual(cpu["cpu"], "13th Gen Intel® Core™ i5-13420H")
        self.assertEqual(cpu["cpuDetails"], "8 cores · 12 threads · up to 4.60 GHz")

        mem = system_info.parse_meminfo(
            "MemTotal:       16777216 kB\n"
            "MemAvailable:   10485760 kB\n"
            "SwapTotal:       4194304 kB\n"
            "SwapFree:        4194304 kB\n"
        )
        self.assertEqual(mem["memory"], "6.0 GiB / 16.0 GiB")
        self.assertEqual(mem["swap"], "0 B / 4.0 GiB")

        df_out = (
            "Filesystem     Type  1K-blocks      Used Available Use% Mounted on\n"
            "/dev/nvme0n1p2 btrfs 104857600  52428800  52428800  50% /\n"
        )
        disk = system_info.parse_df_root(df_out)
        self.assertEqual(disk["disk"], "50.0 GiB / 100.0 GiB")
        self.assertEqual(disk["diskDetails"], "btrfs · /dev/nvme0n1p2 · 50% used")


if __name__ == "__main__":
    unittest.main()
