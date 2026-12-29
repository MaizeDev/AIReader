"""Select an available iOS 26+ iPhone from `simctl list devices available -j`."""
import json
import os
import re
import sys


def select(devices, requested):
    candidates = []
    for runtime, phones in devices.items():
        match = re.fullmatch(r'com.apple.CoreSimulator.SimRuntime.iOS-(\d+(?:-\d+)*)', runtime)
        if not match:
            continue
        version = tuple(map(int, match[1].split('-')))
        for phone in phones:
            if not phone.get('isAvailable') or '.iPhone-' not in phone.get('deviceTypeIdentifier', ''):
                continue
            if requested:
                # 显式指定的模拟器不按运行时版本过滤。
                if phone['udid'] != requested:
                    continue
            elif version[0] < 26:
                # 部署目标 iOS 26.1，优先复用 iOS 26 及以上的 iPhone 模拟器。
                continue
            candidates.append((version, phone['state'] == 'Booted', phone['name'], phone['udid']))
    if not candidates:
        sys.exit('未找到可用的 iOS 26+ iPhone 模拟器，请检查 Xcode 运行时和 SIMULATOR_UDID。')
    version, _, name, udid = max(candidates)
    print(f"==> {name} / iOS {'.'.join(map(str, version))} ({udid})", file=sys.stderr)
    return udid


if __name__ == '__main__':
    print(select(json.load(sys.stdin)['devices'], os.getenv('SIMULATOR_UDID')))
