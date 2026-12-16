(() => {
    if (document.getElementById('voron-sound-panel')) return;

    const style = document.createElement('style');
    style.textContent = `
      #voron-sound-launcher {
        position: fixed; right: 20px; bottom: 20px; z-index: 99999;
        border: 1px solid #555; border-radius: 24px;
        padding: 10px 17px; background: #313244; color: #cdd6f4;
        font: 14px sans-serif; cursor: pointer; box-shadow: 0 2px 10px #0008;
      }
      #voron-sound-panel {
        position: fixed; right: 20px; bottom: 75px; z-index: 99999;
        width: min(300px, calc(100vw - 40px)); box-sizing: border-box;
        padding: 18px; border: 1px solid #555; border-radius: 12px;
        background: #181825; color: #eee; font: 14px sans-serif;
        box-shadow: 0 4px 20px #0009;
      }
      #voron-sound-panel[hidden] { display: none; }
      #voron-sound-panel input { width: 100%; margin: 16px 0; accent-color: #89b4fa; }
      #voron-sound-panel button {
        border: 0; border-radius: 6px; padding: 9px 14px;
        background: #89b4fa; color: #2b1d2d; font-weight: bold; cursor: pointer;
      }
      #voron-sound-panel button:disabled { opacity: .5; cursor: wait; }
      #voron-sound-panel .sound-row {
        display: flex; justify-content: space-between; align-items: center;
      }
      #voron-sound-status { color: #aaa; font-size: 12px; margin-top: 12px; }
      #voron-sound-launcher {
        font-weight: bold;
      }
    `;
    document.head.appendChild(style);

    const launcher = document.createElement('button');
    launcher.id = 'voron-sound-launcher';
    launcher.textContent = '♪ Sound';

    const panel = document.createElement('section');
    panel.id = 'voron-sound-panel';
    panel.hidden = true;
    panel.innerHTML = `
      <div class="sound-row">
        <strong>NOTIFICATION SOUND</strong>
        <strong id="voron-sound-value">--%</strong>
      </div>
      <input id="voron-sound-slider" type="range" min="0" max="100" step="1" value="30">
      <div class="sound-row">
        <span>MUTED</span><span>MAXIMUM</span>
      </div>
      <button id="voron-sound-toggle" type="button">Mute</button>
      <div id="voron-sound-status">Loading volume...</div>
    `;

    document.body.append(launcher, panel);

    const slider = panel.querySelector('#voron-sound-slider');
    const value = panel.querySelector('#voron-sound-value');
    const status = panel.querySelector('#voron-sound-status');
    const toggle = panel.querySelector('#voron-sound-toggle');

    function showVolume(volume) {
        slider.value = volume;
        value.textContent = volume + '%';

        let icon;

        if (volume === 0) {
            icon = '\u{1F507}';
        } else if (volume <= 33) {
            icon = '\u{1F508}';
        } else if (volume <= 66) {
            icon = '\u{1F509}';
        } else {
        icon = '\u{1F50A}';
        }

        launcher.textContent = icon + ' SOUND ' + volume + '%';

        toggle.textContent = volume === 0 ? 'UNMUTE' : 'MUTE';
        status.textContent = volume === 0 ? 'Sound muted' : 'Sound enabled';
    }

    async function request(url, options) {
        const response = await fetch(url, options);
        const data = await response.json();
        if (!response.ok || data.error) {
            throw new Error(data.error?.message || 'Moonraker request failed');
        }
        return data;
    }

    async function loadVolume() {
        try {
            const data = await request(
                '/server/files/config/sound_settings.json',
                { cache: 'no-store' }
            );
            showVolume(data.volume);
            status.textContent = 'Volume loaded';
        } catch (error) {
            status.textContent = 'Could not load volume: ' + error.message;
        }
    }

    launcher.addEventListener('click', () => {
        panel.hidden = !panel.hidden;
        if (!panel.hidden) loadVolume();
    });

    slider.addEventListener('input', () => {
        value.textContent = slider.value + '%';
    });

    slider.addEventListener('change', async () => {
        const volume = Number(slider.value);
        slider.disabled = true;
        status.textContent = 'Saving...';
        try {
            await request('/printer/gcode/script', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                    script: 'SOUND_VOLUME VOLUME=' + volume
                })
            });
            showVolume(volume);
            status.textContent = 'Volume saved';
        } catch (error) {
            status.textContent = 'Save failed: ' + error.message;
            await loadVolume();
        } finally {
            slider.disabled = false;
        }
    });

    toggle.addEventListener('click', async () => {
        const muted = Number(slider.value) === 0;
        toggle.disabled = true;
        status.textContent = muted ? 'Unmuting...' : 'Muting...';

        try {
            await request('/printer/gcode/script', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({
                script: muted ? 'SOUND_UNMUTE' : 'SOUND_MUTE'
                })
            });

            await loadVolume();
        } catch (error) {
        status.textContent = 'Failed: ' + error.message;
        } finally {
            toggle.disabled = false;
        }
    });
    loadVolume();
})();
