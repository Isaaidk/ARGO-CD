'use strict';

function resolveReleaseVariant(version) {
  return /^(?:v?2)(?:$|[.-])/i.test(String(version).trim()) ? 'v2' : 'v1';
}

module.exports = resolveReleaseVariant;
