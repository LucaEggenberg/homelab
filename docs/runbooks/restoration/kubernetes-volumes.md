# Restoring Kubernetes Volumes (Longhorn)

Longhorn backs up PVCs to `nfs://p-storage-1.eggenberg.io:/mnt/Storage/backups/kube`.

---

## 1. Pause Reconciliation & Scale Down the Workload

Prevent ArgoCD from fighting manual changes and ensure no pod is actively writing to the volume:

1. In ArgoCD (https://argocd.kube.eggenberg.io), disable **Auto-Sync** on the affected application (or scale down after noting it won't auto-revert `replicas` if selfHeal is off).
2. Identify the PVC and scale down the workload
   ```sh
   kubectl -n <namespace> get pvc
   kubectl -n <namespace> scale deployment/<name> --replicas=0
   # or for StatefulSets:
   kubectl -n <namespace> scale statefulset/<name> --replicas=0
   ```
3. Wait until all pods using the PVC terminate and the volume shows **Detached** in Longhorn.

---

## 2. Restore the Backup in Longhorn

1. Open the Longhorn UI (https://longhorn.kube.eggenberg.io).
2. Navigate to **Backup** -> select the backed-up volume -> click **Show Backups**.
3. Pick the target timestamp and click **Restore**:
  - **Name:** Give the restored volume a clear name (e.g. `<pvc-name>-restored` or the original PV name if the old volume was already deleted).
  - **Number of Replicas:** `3`
  - **Data Engine:** `v1`
4. Wait until the restored volume finishes downloading and shows **Detached / Healthy** under **Volume**.

---

## 3. Rebind the Restored Volume to the PVC

1. Delete the old PVC (and confirm the old PV/Longhorn volume is removed or renamed so there is no conflict):
   ```sh
   kubectl -n <namespace> delete pvc <pvc-name>
   ```
2. In the Longhorn UI under **Volume**, select the newly restored volume -> click **Create PV/PVC**:
  - **PV Name:** `<pvc-name>-pv` (or keep default)
  - **Create PVC:** Checked
  - **Namespace:** `<namespace>`
  - **PVC Name:** `<pvc-name>` (must match the exact claim name in the workload manifest)
  - **Storage Class:** Match the original StorageClass so recurring backup jobs re-attach automatically.
3. Confirm the PVC is `Bound`:
   ```sh
   kubectl -n <namespace> get pvc <pvc-name>
   ```

> **Note:** Check the restored volume's **Recurring Jobs** tab in Longhorn afterward to verify the `longhorn-snapshots` and backup group labels are still attached.

---

## 4. Scale Back Up & Verify

```sh
kubectl -n <namespace> scale deployment/<name> --replicas=1
kubectl -n <namespace> get pods -w
kubectl -n <namespace> logs deployment/<name> --tail=50
```

Once the application is healthy and data is verified:
1. Re-enable **Auto-Sync** in ArgoCD (if disabled in Step 1).
2. Remove any old/broken leftover Longhorn volume once you are confident the restore is good.