// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
// Phone Probe: PNG capture and authenticated input share one owned session.
// The capture future is retained while input is serviced, never restarted by a tap.
async fn run_png_input_probe(
    readiness: &DeveloperReady,
    adapter: &mut tcp::handle::AdapterHandle,
    handshake: &mut RsdHandshake,
    emitter: &EventEmitter,
    mut controls: ControlGate,
    mut cancellation: tokio::sync::watch::Receiver<bool>,
) -> Result<(), PublicFailure> {
    for name in [UNIVERSAL_HID_SERVICE, INDIGO_HID_SERVICE, ORIENTATION_SERVICE] {
        require_prepared_service(handshake, name)?;
    }
    emitter.phase(DhConnectionPhase::OpeningInput, DhSessionState::Connected)?;
    let mut universal_hid = stage(INPUT_TIMEOUT, input_service_connection_failed(),
        UniversalHidServiceClient::connect_rsd(adapter, handshake)).await?;
    let mut indigo_hid = stage(INPUT_TIMEOUT, input_service_connection_failed(),
        IndigoHidClient::connect_rsd(adapter, handshake)).await?;
    let mut orientation = stage(INPUT_TIMEOUT, orientation_service_connection_failed(),
        OrientationServiceClient::connect_rsd(adapter, handshake)).await?;
    let initial_orientation = stage(INPUT_TIMEOUT, orientation_state_failed(),
        orientation.current_orientation()).await?;

    // iOS can suppress its software keyboard as long as a hardware keyboard
    // is registered. Own a separate connection only during a burst of typing.
    // Touch and Home stay connected, including during keyboard teardown.
    let mut keyboard = None;
    let mut idle_at = tokio::time::Instant::now();
    let mut cleanup = InputCleanupState::default();
    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
    controls.enable_input();
    emitter.input_ready()?;
    let mut reconnecting = false;
    let result = 'probe: loop {
        // Keep adapter and handshake available for lazy keyboard registration.
        {
            let capture = async {
                let dimensions = read_probe_frame(&mut screen, emitter).await?;
                let mut geometry = DhDisplayGeometry {
                    pixel_width: dimensions.width, pixel_height: dimensions.height,
                    orientation: DhOrientation::Unknown as u32,
                    non_flat_orientation: DhOrientation::Unknown as u32,
                    orientation_locked: 0, reserved: [0; 7],
                };
                update_geometry_orientation(&mut geometry, &initial_orientation)?;
                emitter.display_geometry(geometry)?;
                emitter.phase(DhConnectionPhase::Ready, DhSessionState::Connected)?;
                tokio::time::sleep(Duration::from_millis(65)).await;
                Ok::<(), PublicFailure>(())
            };
            tokio::pin!(capture);
            loop {
                tokio::select! {
                    biased;
                    _ = cancellation.changed() => break 'probe Ok(()),
                    _ = tokio::time::sleep_until(idle_at), if keyboard.is_some() => {
                        // A Tap returns only after key-up. Dropping the dedicated
                        // service removes the keyboard without cancelling a drag.
                        keyboard = None;
                    }
                    command = controls.receive() => {
                        let Some(command) = command else {
                            break 'probe Err(PublicFailure::new("control_channel_closed",
                                "png_input", false, "The input channel closed."));
                        };
                        if !png_input_command_allowed(&command) {
                            break 'probe Err(PublicFailure::new("unsupported_probe_command",
                                "png_input", false, "Unsupported input command."));
                        }
                        if let ControlCommand::Keyboard(intent) = command {
                            // This app sends balanced taps only, never held keys.
                            if !matches!(intent, KeyboardIntent::Tap { .. }) {
                                break 'probe Err(invalid_keyboard_transition());
                            }
                            if keyboard.is_none() {
                                let attach = async {
                                    let mut client = stage(INPUT_TIMEOUT, input_service_connection_failed(),
                                        UniversalHidServiceClient::connect_rsd(adapter, handshake)).await?;
                                    let id = stage(INPUT_TIMEOUT, input_service_connection_failed(),
                                        client.create_keyboard_service(&KeyboardServiceConfiguration::default())).await?;
                                    tokio::time::sleep(Duration::from_millis(300)).await;
                                    Ok::<_, PublicFailure>((client, id))
                                };
                                keyboard = Some(tokio::select! {
                                    biased;
                                    _ = cancellation.changed() => break 'probe Ok(()),
                                    outcome = attach => match outcome {
                                        Ok(pair) => pair,
                                        Err(error) => break 'probe Err(error),
                                    },
                                });
                            }
                            if let Some((client, id)) = keyboard.as_mut() {
                                let mut sink = HidKeyboardStateSink { universal_hid: client, keyboard_service_id: *id };
                                let mut keys = InputCleanupState::default();
                                if let Err(error) = send_probe_tap(intent, &mut keys, &mut sink).await {
                                    cleanup_inputs(&mut keys, client, *id, &mut indigo_hid).await;
                                    break 'probe Err(error);
                                }
                            }
                            idle_at = tokio::time::Instant::now() + Duration::from_millis(450);
                        } else {
                            // Restore the normal layout before any subsequent touch.
                            keyboard = None;
                            if let Err(error) = handle_control_command(command, None, 0,
                                &mut universal_hid, 0, &mut indigo_hid, &mut orientation, &mut cleanup).await {
                                break 'probe Err(error);
                            }
                        }
                    }
                    outcome = &mut capture => {
                        match outcome {
                            Ok(()) => reconnecting = false,
                            Err(error) if reconnecting => break 'probe Err(error),
                            Err(_) => reconnecting = true,
                        }
                        break;
                    }
                }
            }
        }
        if reconnecting {
            screen = match open_screenshot_service(readiness, adapter, handshake).await {
                Ok(client) => client,
                Err(error) => break 'probe Err(error),
            };
        }
    };
    drop(keyboard);
    cleanup_inputs(&mut cleanup, &mut universal_hid, 0, &mut indigo_hid).await;
    result
}


// Give iOS a separate modifier-down report before sending the key.
// A simultaneous report can insert the bare letter instead of Command-A/C/V.
// Keep cleanup state accurate until each release has completed.
async fn send_probe_tap(
    intent: KeyboardIntent,
    keys: &mut InputCleanupState,
    sink: &mut impl KeyboardStateSink,
) -> Result<(), PublicFailure> {
    let KeyboardIntent::Tap { usage, modifiers } = intent else {
        return Err(invalid_keyboard_transition());
    };
    if modifiers == 0 {
        return handle_keyboard_intent_with_sink(intent, keys, sink).await;
    }
    let mut held = BTreeMap::new();
    for bit in 0..8 {
        if modifiers & (1 << bit) != 0 { held.insert(0xE0 + bit, 0u8); }
    }
    if held.contains_key(&usage) { return Err(invalid_keyboard_transition()); }
    let mut chord = held.clone();
    chord.insert(usage, 0);
    for report in [held.clone(), chord, held, BTreeMap::new()] {
        sink.replace(keyboard_usages(&report)?).await
            .map_err(|error| classify_hid_error(error, "keyboard_input"))?;
        keys.pressed_keys = report;
        if !keys.pressed_keys.is_empty() {
            tokio::time::sleep(Duration::from_millis(55)).await;
        }
    }
    Ok(())
}
