//! Recibe los trabajos de la impresora por una tubería con nombre: el puerto de la impresora es
//! `\\.\pipe\PDFLight` y el spooler abre una conexión por trabajo. A diferencia de un puerto a
//! fichero, dos trabajos seguidos no se pisan, y si la app no está en marcha el trabajo se queda
//! en la cola de Windows hasta que haya alguien escuchando.

use crate::logic::jobs_dir;
use std::fs;
use std::io::Write;
use std::path::PathBuf;
use std::ptr::{null, null_mut};
use std::time::Duration;
use windows_sys::Win32::Foundation::*;
use windows_sys::Win32::Storage::FileSystem::{PIPE_ACCESS_INBOUND, ReadFile};
use windows_sys::Win32::System::Pipes::*;

pub const PIPE_NAME: &str = r"\\.\pipe\PDFLight";

/// Escucha en un hilo aparte y llama a `on_job` con el PostScript de cada trabajo recibido.
pub fn listen(on_job: impl Fn(PathBuf) + Send + 'static) {
    std::thread::spawn(move || unsafe {
        let name: Vec<u16> = PIPE_NAME.encode_utf16().chain(Some(0)).collect();
        let create = || {
            CreateNamedPipeW(
                name.as_ptr(),
                PIPE_ACCESS_INBOUND,
                PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
                PIPE_UNLIMITED_INSTANCES,
                0,
                1 << 16,
                0,
                null(),
            )
        };
        let mut listening = create();
        let mut sequence = 0u32;
        loop {
            if listening == INVALID_HANDLE_VALUE {
                // Otra sesión de Windows tiene ya la tubería: se reintenta por si la suelta.
                std::thread::sleep(Duration::from_secs(5));
                listening = create();
                continue;
            }
            let connected = ConnectNamedPipe(listening, null_mut()) != 0 || GetLastError() == ERROR_PIPE_CONNECTED;
            // Antes de leer este trabajo ya hay otra instancia esperando al siguiente.
            let connection = std::mem::replace(&mut listening, create());
            if connected {
                sequence += 1;
                if let Some(path) = receive(connection, sequence) {
                    on_job(path);
                }
            }
            DisconnectNamedPipe(connection);
            CloseHandle(connection);
        }
    });
}

/// Vuelca la conexión a un `.ps` en `jobs_dir`. Devuelve `None` si no llegó nada o no se pudo guardar.
unsafe fn receive(connection: HANDLE, sequence: u32) -> Option<PathBuf> {
    fs::create_dir_all(jobs_dir()).ok()?;
    let seconds = std::time::UNIX_EPOCH.elapsed().map(|d| d.as_secs()).unwrap_or(0);
    let path = jobs_dir().join(format!("{seconds}-p{sequence:05}.ps"));
    // Se escribe con otra extensión y se renombra al final: un trabajo a medias nunca parece completo.
    let partial = path.with_extension("part");
    let mut file = fs::File::create(&partial).ok()?;
    let mut buffer = vec![0u8; 1 << 16];
    let mut total = 0u64;
    let mut failed = false;
    loop {
        let mut read = 0u32;
        // Devuelve 0 cuando el spooler cierra su extremo (ERROR_BROKEN_PIPE): fin del trabajo.
        if unsafe { ReadFile(connection, buffer.as_mut_ptr(), buffer.len() as u32, &mut read, null_mut()) } == 0 || read == 0 {
            break;
        }
        if file.write_all(&buffer[..read as usize]).is_err() {
            failed = true;
            break;
        }
        total += read as u64;
    }
    drop(file);
    if failed || total == 0 || fs::rename(&partial, &path).is_err() {
        let _ = fs::remove_file(&partial);
        return None;
    }
    Some(path)
}
