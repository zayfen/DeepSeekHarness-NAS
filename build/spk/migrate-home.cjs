const fs = require('node:fs');
const path = require('node:path');

const [phase, root, upgradeDir, version, targetVersion, packageVar] = process.argv.slice(2);

function checkVersion(value) {
  if (!/^v?\d+\.\d+\.\d+(?:-[a-zA-Z0-9._-]+)?$/.test(value)) {
    throw new Error('无法确认套件完整版本，拒绝猜测数据目录');
  }
}

function existsAs(file, type) {
  const stat = fs.lstatSync(file, { throwIfNoEntry: false });
  if (!stat) return false;
  if (!stat[type]()) throw new Error('路径类型异常或为软链: ' + file);
  return true;
}

function emptyHome(home) {
  return !existsAs(home, 'isDirectory') || fs.readdirSync(home).length === 0;
}

function copyHome(source, staged, target) {
  existsAs(path.join(source, '.credentials.yaml'), 'isFile');
  const aliases = new Set([source, fs.realpathSync(source), path.join(packageVar, version, '.dsh')]);
  fs.cpSync(source, staged, {
    recursive: true,
    verbatimSymlinks: true,
    preserveTimestamps: true,
    filter(file, dest) {
      const stat = fs.lstatSync(file);
      if (stat.isFile() || stat.isDirectory()) return true;
      if (!stat.isSymbolicLink()) throw new Error('无法迁移特殊文件: ' + file);
      const link = fs.readlinkSync(file);
      for (const alias of aliases) {
        if (link === alias || link.startsWith(alias + '/')) {
          fs.symlinkSync(target + link.slice(alias.length), dest);
          return false;
        }
      }
      return true;
    },
  });
  fs.chmodSync(staged, 0o700);
  const credentials = path.join(staged, '.credentials.yaml');
  if (existsAs(credentials, 'isFile')) fs.chmodSync(credentials, 0o600);
}

function hasPorts(file) {
  if (!existsAs(file, 'isFile')) return false;
  const seen = new Set();
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const match = /^(PROXY_PORT|DSH_PORT|CONTAINER_PORT)=(.*)$/.exec(line);
    if (!match) continue;
    const [, key, value] = match;
    if (seen.has(key) || !/^\d+$/.test(value) || Number(value) < 1 || Number(value) > 65535) {
      throw new Error('端口重复或无效: ' + file + ' ' + key);
    }
    seen.add(key);
  }
  return true;
}

function prepare(marker, target) {
  const source = path.join(root, version);
  if (!existsAs(source, 'isDirectory')) throw new Error('找不到上版数据目录: ' + source);
  const home = path.join(source, '.dsh');
  const ports = path.join(source, 'ports');
  const copyPorts = !hasPorts(path.join(target, 'ports')) && hasPorts(ports);
  const nextHome = path.join(target, '.dsh');
  const stage = fs.mkdtempSync(path.join(root, '.dsh-upgrade-'));
  try {
    if (source !== target && emptyHome(nextHome) && !emptyHome(home)) {
      copyHome(home, path.join(stage, '.dsh'), nextHome);
    }
    if (copyPorts) fs.copyFileSync(ports, path.join(stage, 'ports'));
    fs.writeFileSync(marker, path.basename(stage), { mode: 0o600, flag: 'wx' });
    console.error('[upgrade] 已暂存 ' + version + ' → ' + targetVersion + ': ' +
      (fs.readdirSync(stage).join(', ') || '无需复制'));
  } catch (error) {
    fs.rmSync(stage, { recursive: true, force: true });
    throw error;
  }
}

function publish(marker, target) {
  if (version !== targetVersion) throw new Error('安装版本与迁移目标不一致');
  const name = fs.readFileSync(marker, 'utf8');
  if (name === 'done') return;
  if (!/^\.dsh-upgrade-[a-zA-Z0-9]{6}$/.test(name)) throw new Error('无效的迁移暂存标识');
  const stage = path.join(root, name);
  if (!existsAs(stage, 'isDirectory')) throw new Error('迁移暂存目录不存在');
  fs.mkdirSync(target, { recursive: true });
  const home = path.join(target, '.dsh');
  const ports = path.join(target, 'ports');
  if (existsAs(path.join(stage, 'ports'), 'isFile') && !existsAs(ports, 'isFile')) {
    fs.renameSync(path.join(stage, 'ports'), ports);
  }
  if (existsAs(path.join(stage, '.dsh'), 'isDirectory') && emptyHome(home)) {
    fs.renameSync(path.join(stage, '.dsh'), home);
  }
  fs.writeFileSync(marker, 'done');
  fs.rmSync(stage, { recursive: true, force: true });
  console.error('[upgrade] 数据就绪: ' + target);
}

try {
  checkVersion(version);
  checkVersion(targetVersion);
  if (!path.isAbsolute(root) || !path.isAbsolute(upgradeDir)) throw new Error('缺少 DSM 升级目录');
  const marker = path.join(upgradeDir, 'dsh-' + targetVersion);
  const target = path.join(root, targetVersion);
  existsAs(target, 'isDirectory');
  if (phase === 'prepare') prepare(marker, target);
  else if (phase === 'publish') publish(marker, target);
  else throw new Error('未知迁移阶段');
} catch (error) {
  console.error('[upgrade] 数据迁移失败，旧数据保留: ' + error.message);
  process.exitCode = 1;
}
