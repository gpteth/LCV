import { createRouter, createWebHistory } from "vue-router";
import Dashboard from "@/views/Dashboard.vue";
import Earnings from "@/views/Earnings.vue";
import Bonds from "@/views/Bonds.vue";
import BombPool from "@/views/BombPool.vue";
import Admin from "@/views/Admin.vue";
import ReferralLock from "@/views/ReferralLock.vue";
import TeamLock from "@/views/TeamLock.vue";

const router = createRouter({
  history: createWebHistory(),
  routes: [
    { path: "/", redirect: "/dashboard" },
    { path: "/earnings", component: Earnings },
    { path: "/referral-lock", component: ReferralLock },
    { path: "/team-lock", component: TeamLock },
    { path: "/dashboard", component: Dashboard },
    { path: "/bonds", component: Bonds },
    { path: "/bombpool", component: BombPool },
    { path: "/admin", component: Admin }
  ]
});

export default router;


