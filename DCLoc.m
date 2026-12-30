#import "DCLoc.h"

@interface DCLoc ()
@property (nonatomic, strong) NSDictionary<NSString *, NSDictionary<NSString *, NSString *> *> *tables;
@end

@implementation DCLoc

+ (instancetype)shared {
    static DCLoc *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [[DCLoc alloc] init]; });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        [self buildTables];
        NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"DCAppLanguage"];
        if (saved && _tables[saved]) {
            _languageCode = saved;
        } else {
            NSString *pref = [[NSLocale preferredLanguages].firstObject lowercaseString] ?: @"en";
            if ([pref hasPrefix:@"pl"]) _languageCode = @"pl";
            else if ([pref hasPrefix:@"de"]) _languageCode = @"de";
            else if ([pref hasPrefix:@"es"]) _languageCode = @"es";
            else if ([pref hasPrefix:@"fr"]) _languageCode = @"fr";
            else if ([pref hasPrefix:@"uk"]) _languageCode = @"uk";
            else _languageCode = @"en";
        }
    }
    return self;
}

- (void)setLanguageCode:(NSString *)languageCode {
    if (_tables[languageCode]) {
        _languageCode = [languageCode copy];
        [[NSUserDefaults standardUserDefaults] setObject:_languageCode forKey:@"DCAppLanguage"];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
}

- (NSArray<NSDictionary *> *)supportedLanguages {
    return @[
        @{@"code": @"en", @"name": @"English (EN)"},
        @{@"code": @"pl", @"name": @"Polski (PL)"},
        @{@"code": @"de", @"name": @"Deutsch (DE)"},
        @{@"code": @"es", @"name": @"Español (ES)"},
        @{@"code": @"fr", @"name": @"Français (FR)"},
        @{@"code": @"uk", @"name": @"Українська (UK)"}
    ];
}

- (NSString *)stringForKey:(NSString *)key {
    NSString *val = _tables[_languageCode][key];
    if (!val) val = _tables[@"en"][key];
    return val ?: key;
}

- (void)buildTables {
    _tables = @{
        @"en": @{
            @"tab_dashboard": @"Dashboard", @"tab_hardware": @"Hardware", @"tab_system": @"System",
            @"tab_battery": @"Battery", @"tab_network": @"Network", @"tab_processes": @"Processes",
            @"tab_sensors": @"Sensors", @"tab_jailbreak": @"Jailbreak", @"tab_tools": @"Tools",
            @"btn_export": @"Export", @"btn_close": @"Close", @"btn_copy": @"Copy",
            @"btn_cancel": @"Cancel", @"btn_ok": @"OK", @"btn_pause": @"Pause", @"btn_resume": @"Resume",
            @"btn_run": @"Run", @"btn_check": @"Check", @"btn_execute": @"Execute",
            @"lang_title": @"Select Language",
            @"card_cpu": @"Processor (CPU)", @"card_ram": @"Memory (RAM)", @"card_battery": @"Battery & Power",
            @"card_network": @"Network (Live RX / TX)", @"card_storage": @"Storage", @"card_sys_therm": @"System & Thermals",
            @"card_soc": @"Processor / SoC", @"card_gpu": @"Graphics (GPU / OpenGL ES)", @"card_display": @"Display",
            @"card_ram_vm": @"Memory (VM Details)", @"card_mounts": @"Filesystems & Partitions", @"card_audio": @"Audio",
            @"card_dev_os": @"Device & OS", @"card_kernel": @"Kernel (Darwin / XNU)", @"card_jb_env": @"Jailbreak & App Environment",
            @"card_hw_ids": @"Hardware Identifiers (MobileGestalt)", @"card_sysctl_exp": @"Sysctl Explorer (Kernel Parameters)",
            @"card_sysctl_list": @"Key Sysctl Parameters", @"card_bat_live": @"Battery Diagnostics (Live IOKit)",
            @"card_bat_cell": @"Battery Cell Details", @"card_bat_raw": @"Raw IOKit Registry (IOPMPowerSource)",
            @"card_net_live": @"Live Network Throughput (RX Green / TX Amber)", @"card_ping": @"Latency Test (TCP Ping / DNS)",
            @"card_wifi_dns": @"Wi-Fi & DNS", @"card_iface": @"Interface",
            @"card_accel": @"Accelerometer (g)", @"card_gyro": @"Gyroscope (rad/s)", @"card_mag": @"Magnetometer (µT)",
            @"card_motion": @"Orientation (Device Motion)", @"card_thermals": @"Thermal Sensors (IOKit HID / Battery)",
            @"card_env": @"Environment & Display",
            @"card_jb_actions": @"Jailbreak & ROOT Actions", @"card_tweaks": @"Substrate / Substitute Tweaks",
            @"card_nvram": @"NVRAM Variables", @"card_saved_wifi": @"Saved Wi-Fi Networks",
            @"card_daemons": @"LaunchDaemons (System & JB)", @"card_repos": @"Cydia / Sileo / APT Repositories",
            @"card_dpkg": @"Installed dpkg Packages",
            @"card_tests": @"Hardware Tests & Benchmarks", @"card_apps": @"Installed Applications",
            @"sort_ram": @"RAM", @"sort_cpu": @"CPU %", @"sort_pid": @"PID", @"sort_name": @"Name",
            @"search_proc": @"Search process, PID or user...",
            @"core": @"Core", @"used": @"Used", @"free": @"Free", @"total": @"Total",
            @"yes": @"Yes", @"no": @"No", @"enabled": @"ENABLED", @"disabled": @"DISABLED",
            @"btn_sysctl_q": @"Query any sysctl key...", @"btn_crash_logs": @"Browse Crash Logs",
            @"btn_screen_test": @"Screen Test (Pixels)", @"btn_touch_test": @"Multi-Touch Test",
            @"btn_audio_test": @"Audio & Mic (VU)", @"btn_cam_test": @"Camera Preview",
            @"btn_bench_cpu": @"CPU Benchmark", @"btn_bench_ram": @"RAM Benchmark",
            @"btn_bench_nand": @"Storage Benchmark", @"btn_view_report": @"View Full Report",
            @"btn_root_term": @"Root Terminal (#)", @"btn_respring": @"Respring",
            @"btn_uicache": @"Refresh Icons (uicache)", @"btn_ldrestart": @"Soft Reboot (ldrestart)",
            @"btn_clean": @"Clean CrashLogs/tmp", @"btn_hosts": @"View /etc/hosts",
            @"btn_sshd": @"View sshd_config", @"btn_reboot": @"Reboot Device",
            @"bench_hint": @"Tap any benchmark above (CPU, RAM or Storage) to measure real hardware performance.",
            @"ping_hint": @"Tap a target above to measure DNS resolution and TCP RTT latency.",
            @"custom_host": @"Custom host...",
            @"report_exported": @"Report Exported",
            @"report_exported_msg": @"Full diagnostic report copied to clipboard and saved to:",
            @"non_jb_note": @"Non-jailbroken / Non-root mode: Some root-only actions are unavailable."
        },
        @"pl": @{
            @"tab_dashboard": @"Pulpit", @"tab_hardware": @"Sprzęt", @"tab_system": @"System",
            @"tab_battery": @"Bateria", @"tab_network": @"Sieć", @"tab_processes": @"Procesy",
            @"tab_sensors": @"Czujniki", @"tab_jailbreak": @"Jailbreak", @"tab_tools": @"Narzędzia",
            @"btn_export": @"Eksportuj", @"btn_close": @"Zamknij", @"btn_copy": @"Kopiuj",
            @"btn_cancel": @"Anuluj", @"btn_ok": @"OK", @"btn_pause": @"Pauza", @"btn_resume": @"Wznów",
            @"btn_run": @"Wykonaj", @"btn_check": @"Sprawdź", @"btn_execute": @"Wykonaj",
            @"lang_title": @"Wybierz język",
            @"card_cpu": @"Procesor (CPU)", @"card_ram": @"Pamięć RAM", @"card_battery": @"Bateria i zasilanie",
            @"card_network": @"Sieć (Live RX / TX)", @"card_storage": @"Pamięć masowa", @"card_sys_therm": @"System i temperatury",
            @"card_soc": @"Procesor / SoC", @"card_gpu": @"Układ graficzny (GPU / OpenGL ES)", @"card_display": @"Ekran (Display)",
            @"card_ram_vm": @"Pamięć RAM (Szczegóły VM)", @"card_mounts": @"Systemy plików i partycje", @"card_audio": @"Dźwięk (Audio)",
            @"card_dev_os": @"Urządzenie i system operacyjny", @"card_kernel": @"Jądro systemu (Darwin / XNU)", @"card_jb_env": @"Jailbreak i środowisko",
            @"card_hw_ids": @"Identyfikatory sprzętowe (MobileGestalt)", @"card_sysctl_exp": @"Eksplorator Sysctl (Parametry jądra)",
            @"card_sysctl_list": @"Kluczowe parametry sysctl", @"card_bat_live": @"Diagnostyka baterii (Live IOKit)",
            @"card_bat_cell": @"Parametry ogniwa (AppleSmartBattery)", @"card_bat_raw": @"Surowy rejestr IOKit (IOPMPowerSource)",
            @"card_net_live": @"Przepustowość sieci (RX Zielony / TX Bursztyn)", @"card_ping": @"Test opóźnień (TCP Ping / DNS)",
            @"card_wifi_dns": @"Połączenie Wi-Fi i DNS", @"card_iface": @"Interfejs",
            @"card_accel": @"Akcelerometr (g)", @"card_gyro": @"Żyroskop (rad/s)", @"card_mag": @"Magnetometr / Kompas (µT)",
            @"card_motion": @"Orientacja (Device Motion)", @"card_thermals": @"Czujniki temperatury (IOKit HID / Bateria)",
            @"card_env": @"Środowisko i ekran",
            @"card_jb_actions": @"Akcje Jailbreak & ROOT", @"card_tweaks": @"Tweaki Substrate / Substitute",
            @"card_nvram": @"Zmienne NVRAM", @"card_saved_wifi": @"Zapisane sieci Wi-Fi",
            @"card_daemons": @"LaunchDaemons (System & JB)", @"card_repos": @"Repozytoria Cydia / Sileo / APT",
            @"card_dpkg": @"Zainstalowane pakiety dpkg",
            @"card_tests": @"Testy sprzętowe i Benchmarki", @"card_apps": @"Zainstalowane aplikacje",
            @"sort_ram": @"Pamięć", @"sort_cpu": @"CPU %", @"sort_pid": @"PID", @"sort_name": @"Nazwa",
            @"search_proc": @"Szukaj procesu, PID lub użytkownika...",
            @"core": @"Rdzeń", @"used": @"Użyto", @"free": @"Wolne", @"total": @"Razem",
            @"yes": @"Tak", @"no": @"Nie", @"enabled": @"WŁĄCZONY", @"disabled": @"WYŁĄCZONY",
            @"btn_sysctl_q": @"Zapytaj klucz sysctl...", @"btn_crash_logs": @"Przeglądaj Crash Logi",
            @"btn_screen_test": @"Test ekranu (Piksele)", @"btn_touch_test": @"Test Multi-Touch",
            @"btn_audio_test": @"Audio i Mikrofon (VU)", @"btn_cam_test": @"Podgląd Kamery",
            @"btn_bench_cpu": @"Benchmark CPU", @"btn_bench_ram": @"Benchmark RAM",
            @"btn_bench_nand": @"Benchmark Dysku NAND", @"btn_view_report": @"Podgląd Raportu",
            @"btn_root_term": @"Root Terminal (#)", @"btn_respring": @"Respring",
            @"btn_uicache": @"Odśwież ikony (uicache)", @"btn_ldrestart": @"Restart (ldrestart)",
            @"btn_clean": @"Wyczyść CrashLogi/tmp", @"btn_hosts": @"Podgląd /etc/hosts",
            @"btn_sshd": @"Podgląd sshd_config", @"btn_reboot": @"Restart urządzenia",
            @"bench_hint": @"Kliknij dowolny benchmark powyżej (CPU, RAM lub Dysk NAND), aby zmierzyć realną wydajność.",
            @"ping_hint": @"Kliknij cel powyżej, aby zmierzyć czas DNS i TCP RTT.",
            @"custom_host": @"Własny host...",
            @"report_exported": @"Raport wyeksportowany",
            @"report_exported_msg": @"Pełny raport został skopiowany do schowka oraz zapisany w:",
            @"non_jb_note": @"Tryb bez Jailbreak/ROOT: część akcji administracyjnych wymaga uprawnień root."
        },
        @"de": @{
            @"tab_dashboard": @"Übersicht", @"tab_hardware": @"Hardware", @"tab_system": @"System",
            @"tab_battery": @"Akku", @"tab_network": @"Netzwerk", @"tab_processes": @"Prozesse",
            @"tab_sensors": @"Sensoren", @"tab_jailbreak": @"Jailbreak", @"tab_tools": @"Werkzeuge",
            @"btn_export": @"Export", @"btn_close": @"Schließen", @"btn_copy": @"Kopieren",
            @"btn_cancel": @"Abbrechen", @"btn_ok": @"OK", @"btn_pause": @"Pause", @"btn_resume": @"Weiter",
            @"btn_run": @"Start", @"btn_check": @"Prüfen", @"btn_execute": @"Ausführen",
            @"lang_title": @"Sprache wählen",
            @"card_cpu": @"Prozessor (CPU)", @"card_ram": @"Arbeitsspeicher (RAM)", @"card_battery": @"Akku & Strom",
            @"card_network": @"Netzwerk (Live RX / TX)", @"card_storage": @"Speicher", @"card_sys_therm": @"System & Temperaturen",
            @"card_tests": @"Hardware-Tests & Benchmarks", @"card_apps": @"Installierte Apps",
            @"sort_ram": @"RAM", @"sort_cpu": @"CPU %", @"sort_pid": @"PID", @"sort_name": @"Name",
            @"search_proc": @"Prozess, PID oder Benutzer suchen...",
            @"core": @"Kern", @"used": @"Belegt", @"free": @"Frei", @"total": @"Gesamt",
            @"yes": @"Ja", @"no": @"Nein", @"enabled": @"AKTIV", @"disabled": @"INAKTIV",
            @"btn_screen_test": @"Display-Test", @"btn_touch_test": @"Multi-Touch-Test",
            @"btn_audio_test": @"Audio & Mikrofon", @"btn_cam_test": @"Kamera-Vorschau",
            @"btn_bench_cpu": @"CPU-Benchmark", @"btn_bench_ram": @"RAM-Benchmark",
            @"btn_bench_nand": @"Speicher-Benchmark", @"btn_view_report": @"Bericht anzeigen"
        },
        @"es": @{
            @"tab_dashboard": @"Panel", @"tab_hardware": @"Hardware", @"tab_system": @"Sistema",
            @"tab_battery": @"Batería", @"tab_network": @"Red", @"tab_processes": @"Procesos",
            @"tab_sensors": @"Sensores", @"tab_jailbreak": @"Jailbreak", @"tab_tools": @"Herram.",
            @"btn_export": @"Exportar", @"btn_close": @"Cerrar", @"btn_copy": @"Copiar",
            @"btn_cancel": @"Cancelar", @"btn_ok": @"OK", @"btn_pause": @"Pausa", @"btn_resume": @"Seguir",
            @"btn_run": @"Ejecutar", @"btn_check": @"Comprobar", @"btn_execute": @"Ejecutar",
            @"lang_title": @"Seleccionar idioma",
            @"card_cpu": @"Procesador (CPU)", @"card_ram": @"Memoria (RAM)", @"card_battery": @"Batería y energía",
            @"card_network": @"Red (RX / TX en vivo)", @"card_storage": @"Almacenamiento", @"card_sys_therm": @"Sistema y temperaturas",
            @"card_tests": @"Pruebas de hardware y Benchmarks", @"card_apps": @"Aplicaciones instaladas",
            @"sort_ram": @"RAM", @"sort_cpu": @"CPU %", @"sort_pid": @"PID", @"sort_name": @"Nombre",
            @"search_proc": @"Buscar proceso, PID o usuario...",
            @"core": @"Núcleo", @"used": @"Usado", @"free": @"Libre", @"total": @"Total",
            @"yes": @"Sí", @"no": @"No", @"enabled": @"ACTIVO", @"disabled": @"INACTIVO",
            @"btn_screen_test": @"Test Pantalla", @"btn_touch_test": @"Test Multi-Touch",
            @"btn_audio_test": @"Audio y Micro", @"btn_cam_test": @"Vista Cámara",
            @"btn_bench_cpu": @"Benchmark CPU", @"btn_bench_ram": @"Benchmark RAM",
            @"btn_bench_nand": @"Benchmark Disco", @"btn_view_report": @"Ver Informe"
        },
        @"fr": @{
            @"tab_dashboard": @"Accueil", @"tab_hardware": @"Matériel", @"tab_system": @"Système",
            @"tab_battery": @"Batterie", @"tab_network": @"Réseau", @"tab_processes": @"Processus",
            @"tab_sensors": @"Capteurs", @"tab_jailbreak": @"Jailbreak", @"tab_tools": @"Outils",
            @"btn_export": @"Exporter", @"btn_close": @"Fermer", @"btn_copy": @"Copier",
            @"btn_cancel": @"Annuler", @"btn_ok": @"OK", @"btn_pause": @"Pause", @"btn_resume": @"Reprendre",
            @"btn_run": @"Lancer", @"btn_check": @"Vérifier", @"btn_execute": @"Exécuter",
            @"lang_title": @"Choisir la langue",
            @"card_cpu": @"Processeur (CPU)", @"card_ram": @"Mémoire (RAM)", @"card_battery": @"Batterie et alimentation",
            @"card_network": @"Réseau (RX / TX direct)", @"card_storage": @"Stockage", @"card_sys_therm": @"Système et températures",
            @"card_tests": @"Tests matériels et Benchmarks", @"card_apps": @"Applications installées",
            @"sort_ram": @"RAM", @"sort_cpu": @"CPU %", @"sort_pid": @"PID", @"sort_name": @"Nom",
            @"search_proc": @"Rechercher un processus, PID...",
            @"core": @"Cœur", @"used": @"Utilisé", @"free": @"Libre", @"total": @"Total",
            @"yes": @"Oui", @"no": @"Non", @"enabled": @"ACTIF", @"disabled": @"INACTIF",
            @"btn_screen_test": @"Test Écran", @"btn_touch_test": @"Test Multi-Touch",
            @"btn_audio_test": @"Audio & Micro", @"btn_cam_test": @"Aperçu Caméra",
            @"btn_bench_cpu": @"Benchmark CPU", @"btn_bench_ram": @"Benchmark RAM",
            @"btn_bench_nand": @"Benchmark Disque", @"btn_view_report": @"Voir Rapport"
        },
        @"uk": @{
            @"tab_dashboard": @"Огляд", @"tab_hardware": @"Залізо", @"tab_system": @"Система",
            @"tab_battery": @"Батарея", @"tab_network": @"Мережа", @"tab_processes": @"Процеси",
            @"tab_sensors": @"Датчики", @"tab_jailbreak": @"Jailbreak", @"tab_tools": @"Інструм.",
            @"btn_export": @"Експорт", @"btn_close": @"Закрити", @"btn_copy": @"Копіювати",
            @"btn_cancel": @"Скасувати", @"btn_ok": @"OK", @"btn_pause": @"Пауза", @"btn_resume": @"Далі",
            @"btn_run": @"Запустити", @"btn_check": @"Перевірити", @"btn_execute": @"Виконати",
            @"lang_title": @"Оберіть мову",
            @"card_cpu": @"Процесор (CPU)", @"card_ram": @"Пам'ять (RAM)", @"card_battery": @"Батарея та живлення",
            @"card_network": @"Мережа (RX / TX наживо)", @"card_storage": @"Сховище", @"card_sys_therm": @"Система та температури",
            @"card_tests": @"Тести заліза та Бенчмарки", @"card_apps": @"Встановлені програми",
            @"sort_ram": @"RAM", @"sort_cpu": @"CPU %", @"sort_pid": @"PID", @"sort_name": @"Назва",
            @"search_proc": @"Пошук процесу, PID або користувача...",
            @"core": @"Ядро", @"used": @"Зайнято", @"free": @"Вільно", @"total": @"Всього",
            @"yes": @"Так", @"no": @"Ні", @"enabled": @"УВІМК.", @"disabled": @"ВИМК.",
            @"btn_screen_test": @"Тест екрана", @"btn_touch_test": @"Тест Multi-Touch",
            @"btn_audio_test": @"Аудіо та Мікрофон", @"btn_cam_test": @"Тест камери",
            @"btn_bench_cpu": @"Бенчмарк CPU", @"btn_bench_ram": @"Бенчмарк RAM",
            @"btn_bench_nand": @"Бенчмарк диска", @"btn_view_report": @"Повний звіт"
        }
    };
}

@end
