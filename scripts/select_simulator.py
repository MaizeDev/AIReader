"""Select an available compatible iPhone, preferring an already booted device."""
import json
import os
from pathlib import Path
import re
import sys


def version_tuple(value):
    if not re.fullmatch(r'\d+(?:\.\d+){0,2}', value):
        raise ValueError(f'无法解析 iOS 版本：{value}')
    parts = tuple(map(int, value.split('.')))
    return parts + (0,) * (3 - len(parts))


def deployment_target(project):
    """Read the project's scalar deployment fields without a YAML dependency.

    The global iOS minimum and target overrides must agree. Unsupported or
    ambiguous values fail rather than silently lowering the requirement.
    """
    path = []
    defaults = []
    overrides = []
    for line in project.splitlines():
        line = line.split('#', 1)[0].rstrip()
        field = re.fullmatch(r'( *)([\w.-]+):(?: +(.*))?', line)
        if not field:
            continue
        indent, key, value = field.groups()
        while path and path[-1][0] >= len(indent):
            path.pop()
        keys = [part[1] for part in path] + [key]
        if keys == ['options', 'deploymentTarget', 'iOS'] or key == 'IPHONEOS_DEPLOYMENT_TARGET':
            scalar = re.fullmatch(r'''(['"]?)(\d+(?:\.\d+){0,2})\1''', value or '')
            if not scalar:
                raise ValueError('project.yml 的 iOS 部署版本必须是明确的数字版本。')
            version = version_tuple(scalar[2])
            (defaults if keys == ['options', 'deploymentTarget', 'iOS'] else overrides).append(version)
        path.append((len(indent), key))
    if len(defaults) != 1:
        raise ValueError('project.yml 必须有唯一的 options.deploymentTarget.iOS。')
    if any(version != defaults[0] for version in overrides):
        raise ValueError('project.yml 的 iOS 部署版本与目标覆盖值不一致。')
    return defaults[0]


def select(devices, requested, minimum_version):
    candidates = []
    for runtime, phones in devices.items():
        match = re.fullmatch(r'com.apple.CoreSimulator.SimRuntime.iOS-(\d+(?:-\d+){0,2})', runtime)
        if not match:
            continue
        version = version_tuple(match[1].replace('-', '.'))
        if version < minimum_version:
            continue
        for phone in phones:
            if not phone.get('isAvailable') or '.iPhone-' not in phone.get('deviceTypeIdentifier', ''):
                continue
            if requested and phone['udid'] != requested:
                continue
            candidates.append((phone['state'] == 'Booted', version, phone['name'], phone['udid']))
    if not candidates:
        minimum = '.'.join(map(str, minimum_version))
        requested_message = f'，指定设备 {requested}' if requested else ''
        raise ValueError(f'未找到可用的 iOS {minimum}+ iPhone 模拟器{requested_message}，请检查 Xcode 运行时和 SIMULATOR_UDID。')
    return max(candidates)[-1]


if __name__ == '__main__':
    try:
        minimum = deployment_target((Path(__file__).resolve().parent.parent / 'project.yml').read_text())
        selected = select(json.load(sys.stdin)['devices'], os.getenv('SIMULATOR_UDID'), minimum)
    except (OSError, ValueError, KeyError, TypeError) as error:
        sys.exit(str(error))
    print(f"==> 已选择 iOS {'.'.join(map(str, minimum))}+ 兼容 iPhone ({selected})", file=sys.stderr)
    print(selected)
