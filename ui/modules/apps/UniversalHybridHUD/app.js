angular.module('beamng.apps')
.directive('universalHybridHud', [function () {
  return {
    template:
      '<div style="width:100%;height:100%;background:linear-gradient(160deg,rgba(10,14,22,0.92),rgba(14,20,30,0.89));border-radius:10px;padding:9px 11px;box-sizing:border-box;color:#edf2f8;font-family:\'Segoe UI\',Roboto,sans-serif;display:flex;flex-direction:column;justify-content:space-between;box-shadow:0 4px 16px rgba(0,0,0,0.45);user-select:none;" ng-style="rootStyle">' +
        '<div style="display:flex;justify-content:space-between;align-items:center;gap:6px;">' +
          '<div style="display:flex;align-items:center;gap:5px;">' +
            '<span style="display:inline-block;width:7px;height:7px;border-radius:50%;" ng-style="dotStyle"></span>' +
            '<span style="font-size:10px;font-weight:800;letter-spacing:0.8px;color:#dbe7f5;text-transform:uppercase;">Universal Hybrid</span>' +
          '</div>' +
          '<div style="display:flex;gap:4px;">' +
            '<span style="font-size:9px;font-weight:700;padding:1px 5px;border-radius:4px;background:rgba(255,255,255,0.08);color:#9fb2c9;letter-spacing:0.4px;">{{ archText }}</span>' +
            '<span style="font-size:9px;font-weight:700;padding:1px 5px;border-radius:4px;letter-spacing:0.4px;" ng-style="modeStyle">{{ modeText }}</span>' +
          '</div>' +
        '</div>' +

        '<div style="font-size:10px;font-weight:800;letter-spacing:0.5px;text-align:center;padding:2px 6px;border-radius:5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;" ng-style="stateStyle">' +
          '{{ stateText }}' +
        '</div>' +

        '<div style="display:flex;flex-direction:column;gap:4px;">' +
          '<div style="display:flex;justify-content:space-between;align-items:baseline;">' +
            '<span style="font-size:10px;font-weight:600;color:#8fa2b8;text-transform:uppercase;letter-spacing:0.4px;">Bateria EV</span>' +
            '<div>' +
              '<span style="font-size:19px;font-weight:800;line-height:1;" ng-style="socTextStyle">{{ socPct }}%</span>' +
              '<span style="font-size:10px;color:#8fa2b8;margin-left:5px;">{{ remKWh }} / {{ capKWh }} kWh</span>' +
            '</div>' +
          '</div>' +
          '<div style="width:100%;height:9px;background:rgba(255,255,255,0.08);border-radius:4px;overflow:hidden;position:relative;border:1px solid rgba(255,255,255,0.07);">' +
            '<div style="height:100%;transition:width 0.1s linear;" ng-style="socBarStyle"></div>' +
            '<div style="position:absolute;top:0;right:0;bottom:0;left:0;background:repeating-linear-gradient(90deg,transparent,transparent 9.5%,rgba(10,14,22,0.55) 9.5%,rgba(10,14,22,0.55) 10.5%);pointer-events:none;"></div>' +
          '</div>' +
        '</div>' +

        '<div style="display:flex;flex-direction:column;gap:3px;">' +
          '<div style="display:flex;justify-content:space-between;font-size:9px;font-weight:700;letter-spacing:0.4px;">' +
            '<span ng-style="regenLabelStyle">&#9664; RECOVERY</span>' +
            '<span style="color:#8fa2b8;">FLUXO kW</span>' +
            '<span ng-style="powerLabelStyle">EV POWER &#9654;</span>' +
          '</div>' +
          '<div style="width:100%;height:8px;background:rgba(255,255,255,0.07);border-radius:4px;display:flex;overflow:hidden;position:relative;border:1px solid rgba(255,255,255,0.06);">' +
            '<div style="width:50%;height:100%;display:flex;justify-content:flex-end;border-right:1px solid rgba(255,255,255,0.28);box-sizing:border-box;">' +
              '<div style="height:100%;background:linear-gradient(90deg,#12e88a,#3ef29c);box-shadow:0 0 8px rgba(46,242,156,0.7);transition:width 0.08s linear;" ng-style="regenBarStyle"></div>' +
            '</div>' +
            '<div style="width:50%;height:100%;display:flex;justify-content:flex-start;">' +
              '<div style="height:100%;box-shadow:0 0 8px rgba(56,217,255,0.65);transition:width 0.08s linear;" ng-style="powerBarStyle"></div>' +
            '</div>' +
          '</div>' +
          '<div style="display:flex;justify-content:space-between;align-items:baseline;font-size:11px;font-weight:700;">' +
            '<span ng-style="regenValStyle">+{{ regenKW }} <small style="font-size:9px;font-weight:600;">kW</small></span>' +
            '<span style="font-size:10px;color:#62e8a8;font-weight:700;" title="Energia total recuperada nesta viagem">REC {{ recoveredText }}</span>' +
            '<span ng-style="powerValStyle">{{ powerKW }} <small style="font-size:9px;font-weight:600;">kW</small></span>' +
          '</div>' +
        '</div>' +

        '<div style="display:flex;justify-content:space-between;align-items:center;border-top:1px solid rgba(255,255,255,0.09);padding-top:4px;font-size:10px;color:#98abc0;">' +
          '<span>ICE: <strong ng-style="iceStyle">{{ iceText }}</strong></span>' +
          '<span>EV: <strong style="color:#dbe7f5;">{{ torqueNm }}</strong> Nm</span>' +
          '<span><strong style="color:#dbe7f5;">{{ motorRpmText }}</strong> RPM</span>' +
        '</div>' +
      '</div>',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      var streamsList = ['electrics'];
      StreamsManager.add(streamsList);
      scope.$on('$destroy', function () { StreamsManager.remove(streamsList); });

      function resetView() {
        scope.rootStyle = { border: '1px solid rgba(56,217,255,0.32)' };
        scope.dotStyle = { background: '#5e738c', 'box-shadow': '0 0 8px #5e738c' };
        scope.archText = '--';
        scope.modeText = 'OFF';
        scope.modeStyle = { background: 'rgba(255,255,255,0.08)', color: '#8fa2b8' };
        scope.stateText = 'SEM SISTEMA HIBRIDO INSTALADO';
        scope.stateStyle = { background: 'rgba(255,255,255,0.06)', color: '#8fa2b8', border: '1px solid rgba(255,255,255,0.08)' };
        scope.socPct = '0.0';
        scope.socTextStyle = { color: '#7d90a6' };
        scope.socBarStyle = { width: '0%', background: '#5e738c', 'box-shadow': 'none' };
        scope.remKWh = '0.00';
        scope.capKWh = '0.0';
        scope.regenBarStyle = { width: '0%' };
        scope.powerBarStyle = { width: '0%', background: 'linear-gradient(90deg,#18b4f5,#38d9ff)' };
        scope.regenLabelStyle = { color: '#62758c' };
        scope.powerLabelStyle = { color: '#62758c' };
        scope.regenValStyle = { color: '#7d90a6' };
        scope.powerValStyle = { color: '#7d90a6' };
        scope.regenKW = '0.0';
        scope.powerKW = '0.0';
        scope.recoveredText = '0 Wh';
        scope.iceText = '--';
        scope.iceStyle = { color: '#8fa2b8' };
        scope.torqueNm = '0';
        scope.motorRpmText = '0';
      }
      resetView();

      var lastUpdate = 0;

      scope.$on('streamsUpdate', function (event, streams) {
        if (!streams || !streams.electrics) return;
        var now = Date.now();
        if (now - lastUpdate < 65) return;
        lastUpdate = now;

        var el = streams.electrics;
        var active = (el.hybridActive === 1) || (el.hybridBatterySOC !== undefined && el.hybridMotorPowerKW !== undefined);
        if (!active) {
          scope.$evalAsync(resetView);
          return;
        }

        var soc = Math.max(0, Math.min(1, Number(el.hybridBatterySOC) || 0));
        var socPctNum = soc * 100;
        var remKWh = Math.max(0, Number(el.hybridBatteryKWh) || 0);
        var capKWh = Math.max(0, Number(el.hybridBatteryCapKWh) || 0);
        var rawPowerKW = Number(el.hybridMotorPowerKW) || 0;
        var maxPowerKW = Math.max(10, Number(el.hybridMaxPowerKW) || 115);
        var regenKW = Math.max(0, Number(el.hybridRegenKW) || (rawPowerKW < 0 ? -rawPowerKW : 0));
        var maxRegenKW = Math.max(10, Number(el.hybridMaxRegenKW) || 90);
        var evPowerKW = Math.max(0, rawPowerKW);
        var recWh = Math.max(0, Number(el.hybridRecoveredWh) || 0);
        var torqueNm = Math.round(Number(el.hybridMotorTorqueNm) || 0);
        var motorRPM = Math.round(Number(el.hybridMotorRPM) || 0);
        var iceFault = Number(el.hybridIceFault) || 0;
        var iceRunning = Number(el.hybridIceRunning) === 1;
        var modeCode = Number(el.hybridModeCode) || 0;
        var archCode = Number(el.hybridArchCode) || 0;
        var stateCode = Number(el.hybridStateCode) || 0;

        var archText = (archCode === 1) ? 'MILD 48V' : ((archCode === 2) ? 'SERIES' : 'PARALLEL');
        var modeText = (modeCode === 1) ? 'SPORT' : ((modeCode === 2) ? 'TC OFF' : 'COMFORT');
        var modeBg = (modeCode === 1) ? 'rgba(255,95,46,0.22)' : ((modeCode === 2) ? 'rgba(255,56,92,0.24)' : 'rgba(56,217,255,0.16)');
        var modeColor = (modeCode === 1) ? '#ff8b5c' : ((modeCode === 2) ? '#ff6b8b' : '#52e0ff');

        var socColor = '#3ef29c';
        var socBarBg = 'linear-gradient(90deg,#0cc97a,#3ef29c)';
        if (socPctNum < 12) {
          socColor = '#ff5252';
          socBarBg = 'linear-gradient(90deg,#d92b2b,#ff5c5c)';
        } else if (socPctNum < 28) {
          socColor = '#ffba42';
          socBarBg = 'linear-gradient(90deg,#e68a00,#ffba42)';
        } else if (socPctNum > 65) {
          socColor = '#38e8ff';
          socBarBg = 'linear-gradient(90deg,#18b4f5,#3ef29c)';
        }

        var stateText = 'STANDBY - PRONTO';
        var stateBg = 'rgba(255,255,255,0.06)';
        var stateColor = '#9fb2c9';
        var stateBorder = 'rgba(255,255,255,0.08)';
        var borderColor = 'rgba(56,217,255,0.34)';
        var accentColor = '#38d9ff';

        if (stateCode === 7) {
          stateText = 'BATERIA EV DESCARREGADA';
          stateBg = 'rgba(255,60,60,0.22)'; stateColor = '#ff7070'; stateBorder = 'rgba(255,70,70,0.45)';
          borderColor = 'rgba(255,70,70,0.55)'; accentColor = '#ff5252';
        } else if (stateCode === 5) {
          stateText = 'EMERGENCIA EV - SEM COMBUSTIVEL';
          stateBg = 'rgba(255,174,36,0.22)'; stateColor = '#ffd066'; stateBorder = 'rgba(255,174,36,0.55)';
          borderColor = 'rgba(255,174,36,0.65)'; accentColor = '#ffba42';
        } else if (stateCode === 6) {
          stateText = 'EMERGENCIA EV - MOTOR AVARIADO';
          stateBg = 'rgba(255,65,85,0.24)'; stateColor = '#ff8090'; stateBorder = 'rgba(255,75,95,0.58)';
          borderColor = 'rgba(255,75,95,0.65)'; accentColor = '#ff5c70';
        } else if (stateCode === 3) {
          stateText = 'RECOVERY - RECUPERANDO (+' + regenKW.toFixed(1) + ' kW)';
          stateBg = 'rgba(18,232,138,0.18)'; stateColor = '#4ef5a8'; stateBorder = 'rgba(46,242,156,0.45)';
          borderColor = 'rgba(46,242,156,0.58)'; accentColor = '#3ef29c';
        } else if (stateCode === 4) {
          stateText = 'ICE RECARREGANDO (+' + regenKW.toFixed(1) + ' kW)';
          stateBg = 'rgba(32,201,180,0.18)'; stateColor = '#5cf0dc'; stateBorder = 'rgba(46,220,196,0.40)';
          borderColor = 'rgba(46,220,196,0.48)'; accentColor = '#3ee0c8';
        } else if (stateCode === 1) {
          stateText = 'MODO EV - 100% ELETRICO';
          stateBg = 'rgba(30,195,255,0.18)'; stateColor = '#5ce5ff'; stateBorder = 'rgba(56,217,255,0.45)';
          borderColor = 'rgba(56,217,255,0.55)'; accentColor = '#38d9ff';
        } else if (stateCode === 2) {
          stateText = 'HYBRID ASSIST - COMBINADO';
          stateBg = 'rgba(255,130,52,0.18)'; stateColor = '#ffad66'; stateBorder = 'rgba(255,140,66,0.42)';
          borderColor = 'rgba(255,140,66,0.50)'; accentColor = '#ff944d';
        }

        var iceText = iceRunning ? 'ON' : 'OFF';
        var iceColor = iceRunning ? '#ffad66' : '#5ce5ff';
        if (iceFault === 1) { iceText = 'SEM GAS'; iceColor = '#ffba42'; }
        else if (iceFault === 2) { iceText = 'AVARIADO'; iceColor = '#ff5c70'; }

        var regenPct = Math.min(100, (regenKW / maxRegenKW) * 100);
        var powerPct = Math.min(100, (evPowerKW / maxPowerKW) * 100);
        var powerBarBg = (powerPct > 78)
          ? 'linear-gradient(90deg,#18b4f5,#ff944d)'
          : 'linear-gradient(90deg,#18b4f5,#38e8ff)';

        var isRec = (regenKW > 0.3);
        var isDis = (evPowerKW > 0.3);
        var recText = (recWh >= 1000) ? ((recWh / 1000).toFixed(2) + ' kWh') : (Math.round(recWh) + ' Wh');
        var rpmText = (motorRPM >= 1000) ? ((motorRPM / 1000).toFixed(1) + 'k') : String(motorRPM);

        scope.$evalAsync(function () {
          scope.rootStyle = { border: '1px solid ' + borderColor };
          scope.dotStyle = { background: accentColor, 'box-shadow': '0 0 8px ' + accentColor };
          scope.archText = archText;
          scope.modeText = modeText;
          scope.modeStyle = { background: modeBg, color: modeColor };
          scope.stateText = stateText;
          scope.stateStyle = { background: stateBg, color: stateColor, border: '1px solid ' + stateBorder };
          scope.socPct = socPctNum.toFixed(1);
          scope.socTextStyle = { color: socColor };
          scope.socBarStyle = { width: socPctNum.toFixed(1) + '%', background: socBarBg, 'box-shadow': '0 0 10px ' + socColor };
          scope.remKWh = remKWh.toFixed(2);
          scope.capKWh = capKWh.toFixed(1);
          scope.regenBarStyle = { width: regenPct.toFixed(1) + '%' };
          scope.powerBarStyle = { width: powerPct.toFixed(1) + '%', background: powerBarBg };
          scope.regenLabelStyle = { color: isRec ? '#3ef29c' : '#62758c' };
          scope.powerLabelStyle = { color: isDis ? '#38d9ff' : '#62758c' };
          scope.regenValStyle = { color: isRec ? '#3ef29c' : '#7d90a6' };
          scope.powerValStyle = { color: isDis ? '#38d9ff' : '#7d90a6' };
          scope.regenKW = regenKW.toFixed(1);
          scope.powerKW = evPowerKW.toFixed(1);
          scope.recoveredText = recText;
          scope.iceText = iceText;
          scope.iceStyle = { color: iceColor };
          scope.torqueNm = String(torqueNm);
          scope.motorRpmText = rpmText;
        });
      });
    }
  };
}]);
