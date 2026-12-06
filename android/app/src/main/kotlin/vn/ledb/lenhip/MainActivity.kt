package vn.ledb.lenhip

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.compose.collectAsStateWithLifecycle

class MainActivity : ComponentActivity() {
    private val vm: BriefViewModel by viewModels()

    // Xin đúng một quyền mỗi lần, ở foreground, sau khi người dùng bật mục đó (SRS V2.0 §03). Kết quả chỉ báo luồng đã xong;
    // trạng thái thật đọc lại từ getGrantedPermissions().
    private val requestPermission = registerForActivityResult(PermissionController.createRequestPermissionResultContract()) { vm.reload() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            LeNhipTheme {
                val state = vm.state.collectAsStateWithLifecycle().value
                MorningBriefScreen(
                    state = state,
                    onEnable = { type ->
                        vm.enable(type)
                        requestPermission.launch(setOf(HealthConnectSource.permission(type)))
                    },
                    onOpenSettings = { startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS)) },
                    onUpdate = {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=com.google.android.apps.healthdata")))
                    },
                    onConfirmSource = vm::confirmSource,
                    onRefresh = { vm.reload() },
                )
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // Quyền có thể đổi trong Health Connect khi app ở nền: đọc lại mỗi lần quay về.
        vm.reload()
    }
}

