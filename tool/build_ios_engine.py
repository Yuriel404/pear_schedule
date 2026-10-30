#!/usr/bin/env python3
import argparse
import os
from pathlib import Path
import shutil
import subprocess


def run(*args, cwd, env):
    subprocess.run(args, cwd=cwd, env=env, check=True)


def compile_engine(checkout, depot_tools, project, revision, env, jobs):
    actual = subprocess.check_output(
        ['git', 'rev-parse', 'HEAD'], cwd=checkout, text=True,
    ).strip()
    if actual != revision:
        raise SystemExit(f'引擎源码版本须匹配 Flutter SDK：{revision}')
    env['PATH'] = str(depot_tools) + os.pathsep + env['PATH']
    env['DEPOT_TOOLS_UPDATE'] = '0'
    for name in ('ios_glyph_coverage.patch', 'ios_sdk_linker.patch'):
        patch = project / 'tool/engine' / name
        applied = subprocess.run(
            ['git', 'apply', '--reverse', '--check', str(patch)],
            cwd=checkout, capture_output=True,
        ).returncode == 0
        if not applied:
            run('git', 'apply', str(patch), cwd=checkout, env=env)
    source = checkout / 'engine/src'
    run('python3', 'build/mac/darwin_sdk.py', '--as-gclient-hook', cwd=source, env=env)
    run('python3', 'flutter/third_party/dart/tools/generate_package_config.py',
        cwd=source, env=env)
    run('python3', 'flutter/tools/pub_get_offline.py', cwd=source, env=env)
    run('python3', 'flutter/tools/gn', '--ios', '--runtime-mode=profile',
        '--no-lto', '--stripped', '--no-enable-unittests',
        '--no-build-glfw-shell', '--no-build-embedder-examples',
        '--gn-args=symbol_level=0', cwd=source, env=env)
    ninja = shutil.which('ninja')
    if ninja is None:
        raise SystemExit('请安装 Ninja：brew install ninja')
    run(ninja, '-C', 'out/ios_profile', '-j', str(jobs), 'flutter_framework',
        'flutter/lib/snapshot:kernel_platform_files',
        'create_macos_gen_snapshot_arm64_arm64', cwd=source, env=env)
    return source / 'out/ios_profile'


def cache_engine(compiled, output, revision):
    target = output / 'src/out/ios_profile'
    target.mkdir(parents=True, exist_ok=True)
    for name in ('Flutter.xcframework', 'flutter_patched_sdk'):
        shutil.copytree(compiled / name, target / name, dirs_exist_ok=True)
    shutil.copy2(compiled / 'artifacts_arm64/gen_snapshot_arm64', target)
    (output / 'engine.version').write_text(revision + '\n')


def main():
    parser = argparse.ArgumentParser(description='构建字体修复版 iOS 应用')
    parser.add_argument('engine_checkout', type=Path, nargs='?',
                        help='提供已同步依赖的源码目录时编译引擎；留空复用引擎产物')
    parser.add_argument('--flutter-sdk', type=Path, required=True)
    parser.add_argument('--depot-tools', type=Path)
    parser.add_argument('--jobs', type=int, default=4)
    args = parser.parse_args()
    project = Path(__file__).resolve().parent.parent
    sdk = args.flutter_sdk.resolve()
    revision = (sdk / 'bin/internal/engine.version').read_text().strip()
    output = project / 'build/ios_engine'
    env = dict(os.environ)
    if args.engine_checkout:
        if args.depot_tools is None:
            parser.error('编译引擎需要 --depot-tools 路径')
        compiled = compile_engine(args.engine_checkout.resolve(),
                                  args.depot_tools.resolve(), project,
                                  revision, env, args.jobs)
        cache_engine(compiled, output, revision)
    version_file = output / 'engine.version'
    if not version_file.exists() or version_file.read_text().strip() != revision:
        parser.error('请提供匹配 Flutter SDK 的引擎源码目录，生成字体修复引擎')
    source = output / 'src'
    host = source / 'out/host_profile_arm64'
    # 主机工具复用同版本 SDK，设备引擎使用本地编译产物。
    links = {
        host / 'dart-sdk': sdk / 'bin/cache/dart-sdk',
        host / 'font-subset': sdk / 'bin/cache/artifacts/engine/darwin-x64/font-subset',
        host / 'gen/const_finder.dart.snapshot':
            sdk / 'bin/cache/artifacts/engine/darwin-x64/const_finder.dart.snapshot',
        host / 'gen/dart-pkg/sky_engine': sdk / 'bin/cache/pkg/sky_engine',
    }
    for link, target in links.items():
        link.parent.mkdir(parents=True, exist_ok=True)
        if not link.is_symlink():
            link.symlink_to(target, target_is_directory=target.is_dir())
    run(str(sdk / 'bin/flutter'), f'--local-engine-src-path={source}',
        '--local-engine=ios_profile', '--local-engine-host=host_profile_arm64',
        'build', 'ios', '--profile', '--no-pub', cwd=project, env=env)


if __name__ == '__main__':
    main()
