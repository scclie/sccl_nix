local g = import 'github.com/grafana/grafonnet/gen/grafonnet-v13.0.0/main.libsonnet';
local prom = '${DS_PROMETHEUS}';
// Grafana escapes dots as \. in :regex. Keep them literal for the PromQL parser.
local site = 'job="nginx-vhosts",host=~`${site:regex}`';
local query(expr, legend, instant=false) =
  g.query.prometheus.new(prom, expr)
  + g.query.prometheus.withLegendFormat(legend)
  + { refId: 'A', instant: instant, range: !instant };
local panel(id, title, expr, legend, unit, description='', total=false) =
  (if total then g.panel.stat.new(title) else g.panel.timeSeries.new(title))
  + {
    id: id, description: description,
    targets: [query(expr, legend, total)],
    fieldConfig+: { defaults+: { unit: unit, min: 0 } },
    gridPos: { x: (id-1)%2 * 12, y: if total then 5 else 10 + std.floor((id-3)/2)*8, w: 12, h: if total then 5 else 8 },
  };
local sites(id, title, expr, column, unit) = {
  id: id, type: 'table', title: title,
  gridPos: { x: 0, y: 34 + (id-9)*16, w: 24, h: 16 },
  datasource: { type: 'prometheus', uid: prom },
  targets: [query('sort_desc(sum by (host) (' + expr + '))', '', true) + { format: 'table' }],
  transformations: [{
    id: 'organize',
    options: {
      excludeByName: { Time: true },
      renameByName: { host: 'site', Value: column },
    },
  }],
  fieldConfig: { defaults: {}, overrides: [{
    matcher: { id: 'byType', options: 'number' },
    properties: [{ id: 'unit', value: unit }, { id: 'decimals', value: if unit == 'short' then 0 else 2 }],
  }] },
  options: { showHeader: true, cellHeight: 'sm', sortBy: [{ displayName: column, desc: true }] },
};
local net(scope) = 'sccl_network_bytes_total{job="node",scope="' + scope + '"}';
local wg(direction) = 'node_network_' + direction + '_bytes_total{job="node",device="wg0"}';
local speed(selector) = '8 * rate(' + selector + '[$__rate_interval])';
local volume(selector) = 'increase(' + selector + '[$__range])';
local webBytes(direction='') = 'nginx_vts_server_bytes_total{' + site +
  (if direction == '' then '' else ',direction="' + direction + '"') + '}';
local selected(direction='') = 'sum(' + volume(webBytes(direction)) + ')';
local note = 'whole server. the site filter does nothing here. internet vs lan is a best guess based on ip addresses. includes forwarded traffic and vpn.';
local variable = {
  name: 'site', label: 'nginx site', type: 'query',
  datasource: { type: 'prometheus', uid: prom },
  query: 'label_values(nginx_vts_server_requests_total{job="nginx-vhosts"}, host)',
  refresh: 2, multi: true, includeAll: true, allValue: '.+',
  current: { text: 'all', value: '$__all' },
};
local requests(id) = panel(id, 'web - requests/s by site',
  'sum by (host) (rate(nginx_vts_server_requests_total{' + site + '}[$__rate_interval]))',
  '{{host}}', 'reqps', 'how many requests hit each site. aliases count together.');
{
  variable: variable,
  requests: requests,
  dashboard: g.dashboard.new('network')
    + g.dashboard.withUid('network')
    + g.dashboard.withTags(['infrastructure', 'network'])
    + g.dashboard.withRefresh('30s')
    + g.dashboard.withTimezone('browser')
    + g.dashboard.graphTooltip.withSharedCrosshair()
    + { time: { from: 'now-24h', to: 'now' } }
    + g.dashboard.withVariables([
      { name: 'DS_PROMETHEUS', hide: 2, type: 'datasource', query: 'prometheus', current: { text: 'Prometheus', value: 'Prometheus' } },
      variable,
    ])
    + g.dashboard.withPanels([
      panel(11, 'web - traffic for selected sites', selected(), 'total', 'decbytes',
            'what visitors sent and got back in this time range. includes lan. traffic between nginx and upstream servers is separate and doesn’t count here.', true)
      + { gridPos: { x: 0, y: 0, w: 24, h: 5 }, targets+: [
        query(selected('in'), 'from visitors', true) + { refId: 'B' },
        query(selected('out'), 'to visitors', true) + { refId: 'C' },
      ] },
      panel(1, 'server - internet usage', volume(net('external')), '{{direction}}', 'decbytes', note, true),
      panel(2, 'server - lan usage', volume(net('local')), '{{direction}}', 'decbytes', note, true),
      panel(3, 'server - internet speed', speed(net('external')), '{{direction}}', 'bps', note),
      panel(4, 'server - lan speed', speed(net('local')), '{{direction}}', 'bps', note),
      panel(5, 'server - wireguard speed', speed(wg('receive')), 'receive', 'bps', 'inside the tunnel. already counted on the network side, so don’t add it twice.')
      + { targets+: [query(speed(wg('transmit')), 'transmit') + { refId: 'B' }] },
      requests(6),
      panel(7, 'web - upload by site', speed(webBytes('out')), '{{host}}', 'bps', 'how fast each site sends data to visitors, including lan.'),
      panel(8, 'web - responses by status', 'sum by (code) (rate(nginx_vts_server_requests_total{' + site + '}[$__rate_interval]))', '{{code}}', 'reqps'),
      sites(9, 'web - data sent by site', volume(webBytes('out')), 'sent', 'decbytes'),
      sites(10, 'web - requests by site', volume('nginx_vts_server_requests_total{' + site + '}'), 'requests', 'short'),
    ]),
}
